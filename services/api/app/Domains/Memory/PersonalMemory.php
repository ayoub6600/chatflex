<?php

namespace App\Domains\Memory;

use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Long personal memory: what a customer told the octopus about themselves (city, tastes, family names,
 * coming events), kept only with their consent, only for their own chats, and editable by them.
 */
final class PersonalMemory
{
    public const MAX_ITEMS = 80;

    public const MAX_LENGTH = 300;

    /** A follow-up waits a little so it opens a later chat, not the same one. */
    public const FOLLOW_UP_DELAY_HOURS = 6;

    /** [[ME: fact]] or [[ME: fact || a question for later]]; [[FORGET: words]] removes what matches. */
    private const ME_PATTERN = '/\[\[ME:\s*([^\]]{2,600}?)\s*\]\]/u';

    private const FORGET_PATTERN = '/\[\[FORGET:\s*([^\]]{2,120}?)\s*\]\]/u';

    public function enabled(User $user): bool
    {
        return (bool) $user->memory_enabled;
    }

    /** @return list<array{id: int, content: string, follow_up: ?string, source: string, created_at: string}> */
    public function items(int $userId): array
    {
        return DB::table('user_memories')->where('user_id', $userId)->orderBy('id')->get()
            ->map(fn ($row) => ['id' => (int) $row->id, 'content' => (string) $row->content,
                'follow_up' => $row->asked_at === null && $row->follow_up !== null ? (string) $row->follow_up : null,
                'source' => (string) $row->source, 'created_at' => (string) $row->created_at])->all();
    }

    /** Fixed for this customer until their memory changes, so it stays in the cached prefix. */
    public function instruction(User $user): string
    {
        if (! $this->enabled($user)) {
            return '';
        }
        $facts = DB::table('user_memories')->where('user_id', $user->id)->orderBy('id')->pluck('content')->all();
        $known = $facts === [] ? "ما تعرف عليه حتى حاجة لين توا.\n"
            : "اللي تعرفه على الزبون (هو اللي قالهولك وموافق تتذكره):\n- ".implode("\n- ", array_map(fn ($fact) => $this->oneLine((string) $fact), $facts))."\n";

        return "\nذاكرة الزبون (الزبون فعّل «ذاكرتي»):\n".$known
            .'استعمل المعلومات هذي بطبيعية كيف صاحب يعرفه (ناديه باسمه، خذ في بالك مدينته وذوقه)، بدون ما تعددها عليه أو تقول «حسب ذاكرتي». '
            .'لو قالك معلومة شخصية تفيد بعدين (اسمه، مدينته، شغله أو دراسته، ذوقه، أسماء عيلته، أو حاجة جاية زي امتحان أو سفر أو عرس أو موعد)، '
            .'زيد في آخر ردك سطر: [[ME: المعلومة بجملة قصيرة]]. ولو فيها حاجة تستاهل تسأل عليها في محادثة جاية، زيد بعدها || وسؤال قصير دافي، مثلاً: '
            .'[[ME: خوه أحمد عنده امتحان رياضيات الخميس || كيف مشى امتحان الرياضيات متاع أحمد؟]]. '
            .'ما تحفظش كلمات سر ولا أرقام كروت أو حسابات ولا تفاصيل صحية أو مالية حساسة إلا لو طلب صراحة إنك تتذكرها، وما تعاودش تحفظ حاجة محفوظة. '
            ."لو طلب تنسى حاجة، زيد [[FORGET: كلمة منها]] وأكدله إنك نسيتها.\n";
    }

    /** A question waiting from an earlier chat, shown when the customer opens a new one. */
    public function opener(User $user): ?array
    {
        if (! $this->enabled($user)) {
            return null;
        }
        $row = DB::table('user_memories')->where('user_id', $user->id)->whereNotNull('follow_up')->whereNull('asked_at')
            ->where('follow_up_after', '<=', now())->orderBy('id')->first(['id', 'follow_up']);

        return $row === null ? null : ['id' => (int) $row->id, 'text' => (string) $row->follow_up];
    }

    /** The customer answered the opener: asked once, and the model knows what it asked. */
    public function useOpener(User $user, int $id): string
    {
        if (! $this->enabled($user)) {
            return '';
        }
        $row = DB::table('user_memories')->where('id', $id)->where('user_id', $user->id)->whereNull('asked_at')->first(['follow_up']);
        if ($row === null || $row->follow_up === null) {
            return '';
        }
        DB::table('user_memories')->where('id', $id)->update(['asked_at' => now(), 'updated_at' => now()]);

        return "\nفي أول المحادثة هذي سألت الزبون: «".$this->oneLine((string) $row->follow_up).'». رسالته غالبًا رد عليها: تفاعل معاه بدفا '
            ."(افرح معاه لو الأخبار حلوة، وطمّنه لو لا). لو المعلومة اللي في الذاكرة تغيرت، احفظ الجديدة بـ [[ME: ...]].\n";
    }

    /**
     * Pulls the memory notes out of a reply and applies them.
     *
     * @return array{text: string, saved: int, forgotten: int}
     */
    public function apply(User $user, string $reply): array
    {
        $saved = 0;
        $forgotten = 0;
        $enabled = $this->enabled($user);
        if (preg_match_all(self::FORGET_PATTERN, $reply, $matches) > 0 && $enabled) {
            foreach ($matches[1] as $words) {
                $forgotten += $this->forget($user->id, (string) $words);
            }
        }
        if (preg_match_all(self::ME_PATTERN, $reply, $matches) > 0 && $enabled) {
            foreach ($matches[1] as $note) {
                [$fact, $question] = array_pad(array_map('trim', explode('||', (string) $note, 2)), 2, null);
                $saved += $this->add($user->id, (string) $fact, $question, 'chat') !== null ? 1 : 0;
            }
        }
        $text = trim((string) preg_replace([self::ME_PATTERN, self::FORGET_PATTERN], '', $reply));
        $text = (string) preg_replace("/\n{3,}/u", "\n\n", $text);

        return ['text' => $text === '' ? 'تمام 👍' : $text, 'saved' => $saved, 'forgotten' => $forgotten];
    }

    public function add(int $userId, string $content, ?string $followUp = null, string $source = 'manual'): ?int
    {
        $content = $this->oneLine($content, self::MAX_LENGTH);
        if (mb_strlen($content) < 2) {
            return null;
        }
        $key = $this->normalize($content);
        foreach (DB::table('user_memories')->where('user_id', $userId)->pluck('content') as $existing) {
            if ($this->normalize((string) $existing) === $key) {
                return null;
            }
        }
        $followUp = $followUp === null ? null : $this->oneLine($followUp, 200);
        $id = DB::table('user_memories')->insertGetId([
            'user_id' => $userId, 'content' => $content, 'source' => $source,
            'follow_up' => $followUp === null || mb_strlen($followUp) < 4 ? null : $followUp,
            'follow_up_after' => $followUp === null ? null : now()->addHours(self::FOLLOW_UP_DELAY_HOURS),
            'created_at' => now(), 'updated_at' => now(),
        ]);
        // Oldest notes make room for new ones.
        $overflow = DB::table('user_memories')->where('user_id', $userId)->count() - self::MAX_ITEMS;
        if ($overflow > 0) {
            DB::table('user_memories')->where('user_id', $userId)->orderBy('id')->limit($overflow)->delete();
        }

        return $id;
    }

    public function update(int $userId, int $id, string $content): bool
    {
        $content = $this->oneLine($content, self::MAX_LENGTH);

        return mb_strlen($content) >= 2 && DB::table('user_memories')->where('id', $id)->where('user_id', $userId)
            ->update(['content' => $content, 'updated_at' => now()]) > 0;
    }

    public function delete(int $userId, int $id): bool
    {
        return DB::table('user_memories')->where('id', $id)->where('user_id', $userId)->delete() > 0;
    }

    public function clear(int $userId): int
    {
        return DB::table('user_memories')->where('user_id', $userId)->delete();
    }

    /** Removes the notes that contain these words (the customer said «انسى …»). */
    public function forget(int $userId, string $words): int
    {
        $needle = $this->normalize($words);
        if (mb_strlen($needle) < 2) {
            return 0;
        }
        $ids = DB::table('user_memories')->where('user_id', $userId)->get(['id', 'content'])
            ->filter(fn ($row) => str_contains($this->normalize((string) $row->content), $needle))->pluck('id')->all();

        return $ids === [] ? 0 : DB::table('user_memories')->whereIn('id', $ids)->delete();
    }

    private function normalize(string $text): string
    {
        $text = (string) preg_replace('/[\x{064B}-\x{0652}\x{0640}]/u', '', mb_strtolower(trim($text)));
        $text = strtr($text, ['أ' => 'ا', 'إ' => 'ا', 'آ' => 'ا', 'ة' => 'ه', 'ى' => 'ي']);

        return trim((string) preg_replace('/[\s\p{P}]+/u', ' ', $text));
    }

    private function oneLine(string $text, int $max = self::MAX_LENGTH): string
    {
        return mb_substr(trim((string) preg_replace('/\s+/u', ' ', str_replace(['[[', ']]'], '', $text))), 0, $max);
    }
}
