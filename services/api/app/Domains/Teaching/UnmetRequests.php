<?php

namespace App\Domains\Teaching;

use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Monitoring\AppErrors;
use App\Domains\Notifications\PushNotifier;
use App\Domains\Safety\ContentSafety;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Throwable;

/**
 * «طلبات ما تنفذتش»: when a customer asks for something the assistant cannot do (book a flight,
 * send money, a tool it doesn't have, information it doesn't know), it still answers politely and
 * adds a hidden [[CANT: kind | what was missing]] note. The note becomes a row in unmet_requests,
 * grouped by kind for the owner. The owner writes how to handle that kind of request best; that
 * becomes a lasting instruction, and the assistant goes back to each waiting customer with a new answer.
 */
final class UnmetRequests
{
    public const MARKER = '[[CANT:';

    private const PATTERN = '/^[ \t]*\[\[CANT:\s*([^\]\n|]{1,120})(?:\|\s*([^\]\n]{0,400}))?\]\][ \t]*\R?/mu';

    /** Only recent requests are answered again: an answer weeks later would confuse the customer. */
    public const RETRY_DAYS = 30;

    public const RETRY_LIMIT = 25;

    public const INSTRUCTION = "\nطلبات ما تقدرش تنفذها: لو الزبون طلب حاجة ما تقدرش تديرها توا (خدمة ولا أداة ما عندكش، حجز، دفع، تواصل مع جهة، "
        .'معلومة ما تعرفهاش بالتأكيد، ولا ميزة مش موجودة في التطبيق)، رد عليه بلطف وقوله بصراحة إنك ما تقدرش توا وعطيه أحسن بديل تعرفه، '
        .'وزيد في آخر ردك سطر لوحده: [[CANT: نوع الطلب بكلمتين ولا ثلاثة | شن اللي ناقصك باش تنفذه]]. '
        ."نوع الطلب يكون عام (مثلاً «حجز طيران»، «تحويل فلوس»، «موعد طبيب»). ما تكتبش السطر هذا لو نفذت الطلب أو جاوبت عليه، ولا لو الطلب ممنوع أو مسيء.\n";

    private const RETRY_NOTE = "\nهذا طلب قديم من الزبون ما قدرتش تنفذه وقتها، وصاحب المنصة علّمك توا كيف تتعامل معاه. "
        ."رد على الطلب هذا من جديد بأحسن طريقة حسب تعليمات صاحب المنصة، وابدا بجملة قصيرة إنك راجعله بخصوص طلبه.\n";

    /**
     * Pulls the note out of a reply.
     *
     * @return array{text: string, category: ?string, need: ?string}
     */
    public static function extract(string $reply): array
    {
        if (! str_contains($reply, self::MARKER) || preg_match(self::PATTERN, $reply, $match) !== 1) {
            return ['text' => $reply, 'category' => null, 'need' => null];
        }
        $text = trim((string) preg_replace(self::PATTERN, '', $reply));
        $category = self::oneLine($match[1], 80);
        $need = self::oneLine($match[2] ?? '', 300);

        return ['text' => $text === '' ? 'سامحني، هذي ما نقدرش نديرها توا 🙏' : $text,
            'category' => $category === '' ? 'غير مصنّف' : $category, 'need' => $need === '' ? null : $need];
    }

    public function record(?int $userId, ?int $conversationId, ?int $userMessageId, ?int $assistantMessageId, string $request, string $category, ?string $need): void
    {
        try {
            DB::table('unmet_requests')->insert([
                'user_id' => $userId, 'conversation_id' => $conversationId, 'user_message_id' => $userMessageId,
                'assistant_message_id' => $assistantMessageId, 'request' => mb_substr(trim($request), 0, 1000),
                'category' => $category, 'category_key' => self::key($category), 'need' => $need,
                'status' => 'open', 'created_at' => now(), 'updated_at' => now(),
            ]);
        } catch (Throwable $e) {
            // The log must never break the reply it watches.
            report($e);
        }
    }

    public static function key(string $category): string
    {
        $normalized = app(DialectTeacher::class)->normalize($category);

        return mb_substr($normalized === '' ? 'غير مصنف' : $normalized, 0, 80);
    }

    /**
     * The owner taught it how to handle this kind of request: a lasting instruction for every chat,
     * and (when asked) a new answer for each customer who is still waiting.
     *
     * @return array{solved: int, retrying: int, lesson_id: int}
     */
    public function solve(string $categoryKey, string $how, ?int $ownerId, bool $retry): array
    {
        $category = (string) DB::table('unmet_requests')->where('category_key', $categoryKey)->orderByDesc('id')->value('category');
        $lessonId = DB::table('dialect_lessons')->insertGetId([
            'phrase' => DialectTeacher::KNOWLEDGE_PHRASE,
            'guidance' => mb_substr('لما زبون يطلب «'.$category.'»: '.trim($how), 0, 2000),
            'active' => true, 'source' => DialectTeacher::KNOWLEDGE,
            'created_by' => $ownerId, 'updated_by' => $ownerId, 'created_at' => now(), 'updated_at' => now(),
        ]);
        $ids = DB::table('unmet_requests')->where('category_key', $categoryKey)->where('status', 'open')->pluck('id')->all();
        DB::table('unmet_requests')->whereIn('id', $ids)->update(['status' => 'solved', 'lesson_id' => $lessonId, 'updated_at' => now()]);
        $retrying = [];
        if ($retry && $ids !== []) {
            $retrying = DB::table('unmet_requests')->whereIn('id', $ids)->whereNotNull('conversation_id')
                ->where('created_at', '>=', now()->subDays(self::RETRY_DAYS))->orderByDesc('id')
                ->limit(self::RETRY_LIMIT)->pluck('id')->all();
            // Each new answer is a model call: done after the owner's page got its reply.
            DB::table('unmet_requests')->whereIn('id', $retrying)->update(['retry_status' => 'queued']);
            dispatch(fn () => array_map(fn ($id) => app(self::class)->retry((int) $id), $retrying))->afterResponse();
        }

        return ['solved' => count($ids), 'retrying' => count($retrying), 'lesson_id' => $lessonId];
    }

    /** Asks the assistant again, with what the owner taught it, and posts the answer in the customer's chat. */
    public function retry(int $id): string
    {
        $row = DB::table('unmet_requests')->where('id', $id)->first();
        if ($row === null || $row->conversation_id === null || $row->retry_status === 'sent') {
            return 'skipped';
        }
        try {
            $teacher = app(DialectTeacher::class);
            $lessons = $teacher->relevantLessons($row->request);
            $history = DB::table('messages')->where('conversation_id', $row->conversation_id)
                ->when($row->user_message_id !== null, fn ($q) => $q->where('id', '<', $row->user_message_id))
                ->orderByDesc('id')->limit(10)->get(['role', 'content'])->reverse()
                ->map(fn ($m) => ['role' => $m->role, 'content' => (string) $m->content])->values()->all();
            $result = app(AiProvider::class)->respond(new AiRequest(message: $row->request, context: [
                'messages' => $history, 'lessons' => $lessons, 'retry' => true,
                'system' => $teacher->instructions($lessons, [], null, $teacher->rules(), knowledge: $teacher->knowledge(), withMoment: false)
                    .self::INSTRUCTION.self::RETRY_NOTE.ContentSafety::INSTRUCTION,
                'system_tail' => $teacher->moment($lessons),
            ]));
            $reply = $teacher->interpret($result->text);
            $found = self::extract($reply['text']);
            if ($reply['escalate'] || $found['category'] !== null) {
                // Still can't: back in the list, with its new note.
                DB::table('unmet_requests')->where('id', $id)->update(['status' => 'open', 'retry_status' => 'still',
                    'need' => $found['need'] ?? $row->need, 'retried_at' => now(), 'updated_at' => now()]);

                return 'still';
            }
            // Notes meant for the server (reactions, memory, drawings) have no place in a late answer.
            $text = trim((string) preg_replace('/^[ \t]*\[\[[^\]\n]*\]\][ \t]*\R?/mu', '', $found['text']));
            $text = trim((string) preg_replace('/\[\[[^\]\n]*\]\]/u', '', $text));
            if ($text === '') {
                throw new \RuntimeException('Empty retry answer.');
            }
            $messageId = DB::transaction(function () use ($row, $text, $id) {
                $messageId = DB::table('messages')->insertGetId(['conversation_id' => $row->conversation_id, 'role' => 'assistant',
                    'content' => $text, 'created_at' => now(), 'updated_at' => now()]);
                DB::table('conversations')->where('id', $row->conversation_id)->update(['updated_at' => now()]);
                DB::table('unmet_requests')->where('id', $id)->update(['retry_status' => 'sent', 'retry_message_id' => $messageId,
                    'retried_at' => now(), 'updated_at' => now()]);

                return $messageId;
            });
            if ($row->user_id !== null) {
                $preview = mb_substr($text, 0, 120);
                app(PushNotifier::class)->notify((int) $row->user_id, [
                    'ar' => ['رجعتلك بخصوص طلبك 🐙', $preview], 'en' => ['Back about your request 🐙', $preview],
                ], ['screen' => 'chat', 'conversation_id' => (int) $row->conversation_id]);
            }

            return $messageId > 0 ? 'sent' : 'failed';
        } catch (Throwable $e) {
            DB::table('unmet_requests')->where('id', $id)->update(['retry_status' => 'failed', 'retried_at' => now(), 'updated_at' => now()]);
            AppErrors::record('server', 'unmet_retry', class_basename($e), $e->getMessage(), ['unmet_request_id' => $id]);

            return 'failed';
        }
    }

    public static function available(): bool
    {
        return Schema::hasTable('unmet_requests');
    }

    private static function oneLine(string $text, int $limit): string
    {
        return mb_substr(trim(preg_replace('/\s+/u', ' ', $text) ?? $text), 0, $limit);
    }
}
