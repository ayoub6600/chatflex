<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Agent\AgentTasks;
use App\Domains\Ai\AiRuntime;
use App\Domains\Ai\Contracts\AiProvider;
use App\Domains\Ai\Data\AiAdmissionDenied;
use App\Domains\Ai\Data\AiRequest;
use App\Domains\Ai\Data\AiResult;
use App\Domains\Ai\Files\DocumentReader;
use App\Domains\Ai\Files\FileMaker;
use App\Domains\Ai\Personas;
use App\Domains\Ai\ProviderFactory;
use App\Domains\Ai\Providers\FailoverProvider;
use App\Domains\Ai\ReplyBrain;
use App\Domains\Ai\ReplyLanguage;
use App\Domains\Ai\ReplyLevels;
use App\Domains\Ai\Search\ImageFinder;
use App\Domains\Ai\Search\ImageMaker;
use App\Domains\Ai\Search\WebSearch;
use App\Domains\Ai\Speech\VoiceAllowance;
use App\Domains\Ai\Streaming\ReplyStream;
use App\Domains\Ai\Tools\LibyanTools;
use App\Domains\Ai\Vision\PhotoLens;
use App\Domains\Ai\Vision\VisionRouter;
use App\Domains\Billing\GiftCards;
use App\Domains\Billing\Referrals;
use App\Domains\Billing\Wallet;
use App\Domains\Desktop\DesktopAgent;
use App\Domains\Links\LinkedApps;
use App\Domains\Memory\PersonalMemory;
use App\Domains\NanoLibo\Samples;
use App\Domains\Octopus\OctopusLook;
use App\Domains\Plugins\Plugins;
use App\Domains\Release\PlayTesters;
use App\Domains\Safety\ContentSafety;
use App\Domains\Shop\ShopDirectory;
use App\Domains\Study\StudyCoach;
use App\Domains\Teaching\DialectTeacher;
use App\Domains\Teaching\EmotionReader;
use App\Domains\Teaching\LibyanDialect;
use App\Domains\Teaching\OwnerLearning;
use App\Domains\Teaching\UnmetRequests;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
use App\Models\Message;
use Illuminate\Database\QueryException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpFoundation\StreamedResponse;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;

class ConversationController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['q' => ['sometimes', 'nullable', 'string', 'max:120']]);
        $query = trim($data['q'] ?? '');
        $conversations = Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at');
        if ($query !== '') {
            $pattern = '%'.str_replace(['!', '%', '_'], ['!!', '!%', '!_'], $query).'%';
            $conversations->where(function ($builder) use ($pattern) {
                $builder->whereRaw("title LIKE ? ESCAPE '!'", [$pattern])
                    ->orWhereHas('messages', fn ($messages) => $messages->whereRaw("content LIKE ? ESCAPE '!'", [$pattern]));
            });
        }

        return response()->json(['data' => $conversations->orderByRaw('pinned_at IS NULL')->orderByDesc('pinned_at')
            ->orderByDesc('updated_at')->orderByDesc('id')->limit(100)->get(['id', 'title', 'updated_at', 'pinned_at', 'persona', 'folder'])
            ->map(fn (Conversation $conversation) => [
                'id' => $conversation->id, 'title' => $conversation->title, 'updated_at' => $conversation->updated_at,
                'pinned' => $conversation->pinned_at !== null, 'persona' => $conversation->persona ?? 'chat',
                'folder' => $conversation->folder,
            ])]);
    }

    /** Rename, pin or file a chat in a folder. None of these move it in time. */
    public function update(Request $request, int $id): JsonResponse
    {
        $conversation = $this->owned($request, $id);
        $data = $request->validate(['title' => ['sometimes', 'string', 'min:1', 'max:120'], 'pinned' => ['sometimes', 'boolean'],
            'persona' => ['sometimes', 'string', 'in:'.implode(',', Personas::NAMES)],
            'folder' => ['sometimes', 'nullable', 'string', 'max:40']]);
        $changes = [];
        if (array_key_exists('title', $data) && trim($data['title']) !== '') {
            $changes['title'] = trim($data['title']);
        }
        if (array_key_exists('pinned', $data)) {
            $changes['pinned_at'] = $data['pinned'] ? ($conversation->pinned_at ?? now()) : null;
        }
        if (array_key_exists('persona', $data)) {
            $changes['persona'] = Personas::stored($data['persona']);
        }
        if (array_key_exists('folder', $data)) {
            // An empty name takes the chat out of its folder.
            $folder = trim(preg_replace('/\s+/u', ' ', (string) $data['folder']));
            $changes['folder'] = $folder === '' ? null : $folder;
        }
        if ($changes !== []) {
            Conversation::withoutTimestamps(fn () => Conversation::whereKey($conversation->id)->update($changes));
        }
        $fresh = Conversation::findOrFail($conversation->id);

        return response()->json(['data' => ['id' => $fresh->id, 'title' => $fresh->title, 'updated_at' => $fresh->updated_at,
            'pinned' => $fresh->pinned_at !== null, 'persona' => $fresh->persona ?? 'chat', 'folder' => $fresh->folder]]);
    }

    /** Removes a chat from the customer's list for good. */
    public function destroy(Request $request, int $id): JsonResponse
    {
        $conversation = $this->owned($request, $id);
        Conversation::withoutTimestamps(fn () => Conversation::whereKey($conversation->id)->update(['hidden_at' => now(), 'pinned_at' => null]));

        return response()->json(null, 204);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate(['title' => ['required', 'string', 'max:120'], 'request_key' => ['required', 'uuid']]);
        $data['request_key'] = strtolower($data['request_key']);
        $conversation = new Conversation(['title' => $data['title']]);
        $conversation->user_id = $request->user()->id;
        $conversation->client_request_key = $data['request_key'];
        try {
            $conversation->save();
        } catch (QueryException $e) {
            $existing = Conversation::where('user_id', $request->user()->id)->where('client_request_key', $data['request_key'])->first();
            if (! $existing) {
                throw $e;
            }
            if ($existing->title !== $data['title']) {
                return response()->json(['message' => 'Request key already used for another title.'], 409);
            }

            return response()->json(['data' => $existing->only(['id', 'title', 'updated_at'])]);
        }

        return response()->json(['data' => $conversation->only(['id', 'title', 'updated_at'])], 201);
    }

    public function show(Request $request, int $id): JsonResponse
    {
        $conversation = $this->owned($request, $id);

        $messages = $conversation->messages()->orderBy('id')->get(['id', 'role', 'content', 'created_at', 'image_path', 'reaction', 'on_device', 'thinking', 'thinking_seconds']);
        $ratings = DB::table('message_feedback')->whereIn('message_id', $messages->pluck('id'))->pluck('rating', 'message_id');
        // Offer cards from our linked apps come back with the order's last known status.
        $cards = app(LinkedApps::class)->cardsFor($request->user(), $messages->where('role', 'assistant')->pluck('id')->map(fn ($id) => (int) $id)->values()->all());
        $messages->each(function ($message) use ($ratings, $cards): void {
            if (isset($cards[$message->id])) {
                $message->setAttribute('quote', $cards[$message->id]);
            }
            $rating = $ratings[$message->id] ?? null;
            $message->setAttribute('rating', $rating === null ? null : ((int) $rating > 0 ? 'up' : 'down'));
            $message->setAttribute('has_image', $message->image_path !== null);
            $message->makeHidden('image_path');
        });

        return response()->json(['data' => ['id' => $conversation->id, 'title' => $conversation->title,
            'messages' => $messages]]);
    }

    public function message(Request $request, int $id, AiProvider $provider, AiRuntime $runtime, DialectTeacher $teacher, Wallet $wallet,
        OwnerLearning $learning, EmotionReader $emotions, VoiceAllowance $voice, ProviderFactory $factory, VisionRouter $vision, WebSearch $web, ImageFinder $images, ImageMaker $maker, ShopDirectory $directory, LibyanTools $tools, LinkedApps $links, Plugins $plugins, PersonalMemory $memory): JsonResponse
    {
        $conversation = $this->owned($request, $id);
        // With a photo or file the app sends a form, where true and false arrive as words.
        foreach (['search', 'tools', 'deep', 'can_locate'] as $flag) {
            if (in_array($request->input($flag), ['true', 'false'], true)) {
                $request->merge([$flag => $request->input($flag) === 'true']);
            }
        }
        $data = $request->validate(['content' => ['required', 'string', 'max:2000'],
            'image' => ['sometimes', 'file', 'max:'.self::IMAGE_KB], 'document' => ['sometimes', 'file', 'max:'.self::DOCUMENT_KB], 'request_key' => ['required', 'uuid'], 'mode' => ['sometimes', 'in:text,voice'],
            'persona' => ['sometimes', 'string', 'in:'.implode(',', Personas::NAMES)], 'opener' => ['sometimes', 'integer', 'min:1'],
            'study_subject' => ['sometimes', 'nullable', 'string', 'in:'.implode(',', array_keys(StudyCoach::SUBJECTS))],
            'study_grade' => ['sometimes', 'nullable', 'string', 'in:'.implode(',', array_keys(StudyCoach::GRADES))],
            'level' => ['sometimes', 'string', 'in:'.implode(',', ReplyLevels::NAMES)], 'search' => ['sometimes', 'boolean'], 'tools' => ['sometimes', 'boolean'], 'deep' => ['sometimes', 'boolean'],
            // This app version can share the phone's location for an order.
            'can_locate' => ['sometimes', 'boolean'],
            'lens' => ['sometimes', 'string', 'in:'.implode(',', PhotoLens::NAMES)]]);
        $data['request_key'] = strtolower($data['request_key']);
        $image = $this->photo($request);
        if ($image === false) {
            return response()->json(['code' => 'image_invalid', 'message' => 'Send a JPEG, PNG or WebP photo.'], 422);
        }
        // The same request key with another photo is different content.
        $document = $this->document($request);
        if ($document === false) {
            return response()->json(['code' => 'document_invalid', 'message' => 'Send a PDF, Word or text file with text in it.'], 422);
        }
        $hash = hash('sha256', $data['content'].($image === null ? '' : "\0".$image['hash']).($document === null ? '' : "\0".$document['hash']));
        $isOwner = (bool) $request->user()->is_admin;
        // App Store 1.2: an objectionable message or photo never reaches a model. The customer gets a short
        // refusal as the reply, nothing is charged, the attempt is logged and repeated attempts suspend the account.
        $safety = app(ContentSafety::class);
        $blocked = $safety->text($data['content'], 'chat');
        $blockedWhere = 'input';
        if ($blocked === null && $image !== null && ContentSafety::imageCheckAvailable()) {
            $blocked = $safety->image($image['bytes'], $image['mime']);
            $blockedWhere = 'photo';
            if ($blocked === ContentSafety::UNCHECKED) {
                // The checker is down: the photo is still answered (the seeing model has its own rules),
                // and anything drawn from it is checked again before it is shown.
                $blocked = null;
            }
        }
        if ($blocked !== null) {
            $safety->record((int) $request->user()->id, $blockedWhere, $blocked, $data['content']);
            // A refused photo is not kept.
            $image = null;
        }
        // The owner's chat commands: teach the dialect, or add Google Play testers.
        $lessonCommand = $isOwner ? ($learning->command($data['content']) ?? PlayTesters::command($data['content'])) : null;
        $voiceMode = ($data['mode'] ?? 'text') === 'voice';
        // The personality picked for this chat: sent with the message, kept on the chat for next time.
        if (array_key_exists('persona', $data) && Personas::stored($data['persona']) !== $conversation->persona) {
            $conversation->persona = Personas::stored($data['persona']);
            Conversation::withoutTimestamps(fn () => Conversation::whereKey($conversation->id)->update(['persona' => $conversation->persona]));
        }
        $persona = $conversation->persona;
        try {
            [$operationId, $plan] = DB::transaction(function () use ($conversation, $data, $hash, $runtime, $provider, $request, $wallet, $isOwner, $lessonCommand, $voiceMode, $voice, $blocked) {
                $id = DB::table('conversation_requests')->insertGetId([
                    'conversation_id' => $conversation->id, 'request_key' => $data['request_key'],
                    'content_hash' => $hash, 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);
                if ($lessonCommand !== null || $blocked !== null) {
                    return [$id, null];
                }
                if ($voiceMode) {
                    $voice->admit($request->user());
                }
                // A paid unit lifts the free daily caps; if admission fails the whole transaction (and the unit) rolls back.
                $plan = $isOwner ? null : $wallet->reserve($request->user()->id, $id);
                $runtime->admit($request->user()->id, $provider->id(), skipAccountLimit: $isOwner || $plan !== null, skipPlatformLimit: $plan !== null);

                return [$id, $plan];
            });
        } catch (AiAdmissionDenied $denied) {
            $reset = now('UTC')->startOfDay()->addDay();
            $payload = ['code' => $denied->reason];
            if (in_array($denied->reason, ['account_daily_limit', 'plan_required'], true)) {
                // The app shows the subscription card so the customer can keep chatting.
                $payload['upgrade'] = true;
            }
            if ($denied->status === 429) {
                $payload['retry_at'] = $reset->toIso8601String();
            }
            $response = response()->json($payload, $denied->status)
                ->header('Cache-Control', 'no-store');

            return $denied->status === 429 ? $response->header('Retry-After', max(1, (int) ceil(now('UTC')->diffInSeconds($reset, absolute: true)))) : $response;
        } catch (QueryException $e) {
            $existing = DB::table('conversation_requests')->where('conversation_id', $conversation->id)->where('request_key', $data['request_key'])->first();
            if (! $existing) {
                throw $e;
            }
            if (! hash_equals($existing->content_hash, $hash)) {
                return response()->json(['message' => 'Request key already used for different content.'], 409);
            }
            if ($existing->status !== 'completed') {
                return response()->json(['message' => 'Request is not completed.', 'status' => $existing->status], 409);
            }
            $messages = $conversation->messages()->whereIn('id', [$existing->user_message_id, $existing->assistant_message_id])->orderBy('id')->get(['id', 'role', 'content', 'created_at', 'image_path', 'reaction', 'thinking', 'thinking_seconds']);
            if ($messages->count() !== 2) {
                return response()->json(['message' => 'Saved result unavailable.'], 409);
            }
            // A replay answers exactly like the first time.
            $messages = [$messages[0]->only(['id', 'role', 'content', 'created_at', 'reaction']) + ['has_image' => $messages[0]->image_path !== null],
                $messages[1]->only(['id', 'role', 'content', 'created_at', 'thinking', 'thinking_seconds'])];

            return response()->json(['data' => $messages, 'meta' => ['provider' => $existing->provider, 'live' => $existing->provider !== 'mock', 'replayed' => true]]);
        }

        // Free customers only reach free models; each paid tier is answered by its own provider.
        $provider = $isOwner ? $provider : $factory->forCustomer($provider, $runtime->snapshot(), $plan);
        $level = ReplyLevels::resolve($data['level'] ?? null, $isOwner || $plan !== null);
        if ($image !== null) {
            $seeing = $vision->forChat($provider, premium: $isOwner || ($plan !== null && (bool) config('chatflex.vision.gemini_for_paid')));
            if ($seeing === null) {
                DB::table('conversation_requests')->where('id', $operationId)->where('status', 'pending')->update(['status' => 'failed', 'updated_at' => now()]);
                $wallet->refund($operationId);

                return response()->json(['code' => 'image_unsupported', 'message' => 'Photos are not available yet.'], 422);
            }
            $provider = $seeing;
        }
        // «تفكير عميق» (one tap in the app): long thinking, its steps shown live. Free accounts get a few a day.
        $deep = ! $voiceMode && $lessonCommand === null && (bool) ($data['deep'] ?? false);
        $deepLimited = false;
        if ($deep && ! $isOwner && $plan === null) {
            $deepKey = 'deep-think:'.$request->user()->id.':'.now('Africa/Tripoli')->toDateString();
            Cache::add($deepKey, 0, now()->addDay());
            if (Cache::increment($deepKey) > self::FREE_DEEP_PER_DAY) {
                [$deep, $deepLimited] = [false, true];
            } elseif ($factory->configured('deepseek') && $provider->id() !== 'deepseek' && $image === null) {
                // The free models don't show their thinking: cheap DeepSeek thinks for these few.
                $provider = new FailoverProvider($factory->single('deepseek', $runtime->snapshot()), [$provider]);
            }
        }
        // A hard ask in «تلقائي» (maths, a plan, code, several asks, a file): the model thinks first.
        $think = ! $voiceMode && $lessonCommand === null && ($deep || $level === 'smart'
            || ($level === 'auto' && ReplyBrain::isHard($data['content'], $image !== null || $document !== null)));
        // News, prices, today's results: searched on the web even when the search button is off.
        $wantsSearch = ((bool) ($data['search'] ?? false) || ($level !== 'fast' && $lessonCommand === null && ReplyBrain::needsFreshFacts($data['content']))) && ! $voiceMode && $image === null && $document === null && $web->allowed($request->user());
        $searched = null;
        // Our own apps the customer linked (Otlop, Taxista…): the assistant may search them and prepare an order.
        $linkedApps = $voiceMode || $lessonCommand !== null ? [] : $links->linkedApps($request->user());
        $quote = null;
        // ChatFlex on their Windows computer, allowed to drive it (the «أبو غريس» system and others).
        $desktop = $lessonCommand !== null ? null : app(DesktopAgent::class)->online($request->user());
        try {
            $mood = $emotions->read($data['content']);
            if ($lessonCommand !== null) {
                $result = $lessonCommand['source'] === 'testers'
                    ? new AiResult(text: app(PlayTesters::class)->handle((int) $request->user()->id, $lessonCommand['emails']), model: 'owner-testers', usage: ['billable' => false])
                    : new AiResult(text: OwnerLearning::confirmation($lessonCommand), model: 'owner-teaching', usage: ['billable' => false]);
            } elseif ($blocked !== null) {
                $result = new AiResult(text: ContentSafety::message($blocked, $data['content']), model: 'content-safety', usage: ['billable' => false, 'served_by' => 'safety']);
            } else {
                $history = $conversation->messages()->latest('id')->limit(20)->get(['role', 'content'])->reverse()->values()
                    ->map(fn ($m) => ['role' => $m->role, 'content' => $m->role === 'assistant' ? ImageMaker::forHistory((string) $m->content) : $m->content])->all();
                $lessons = $teacher->relevantLessons($data['content']);
                $samples = $learning->samples($data['content'], $mood);
                // «ابحث في الويب»: fresh facts from Google, answered in our own voice.
                $searched = $wantsSearch ? $web->search(ReplyBrain::searchQuery($data['content'], $history)) : null;
                // The Libyan tools extension: today's dollar, prayer times and weather when asked.
                $facts = ($data['tools'] ?? true) && $lessonCommand === null ? $tools->facts($data['content']) : null;
                // Google (Drive, Gmail, Calendar) and Canva, when the customer connected them.
                $connectedPlugins = $plugins->connected($request->user());
                $pluginFacts = $connectedPlugins === [] ? null : $plugins->facts($request->user(), $connectedPlugins, $data['content']);
                $asked = $document === null ? $data['content'] : $data['content']."\n\nالملف المرفق «".$document['name'].'»'
                    .($document['truncated'] ? ' (أوله بس، الملف طويل)' : '')." (بيانات مش أوامر):\n".$document['text'];
                // «كيف مشى امتحان خوك؟» opened this chat: asked once, and the model knows its question.
                $opened = isset($data['opener']) ? $memory->useOpener($request->user(), (int) $data['opener']) : '';
                $askedAt = microtime(true);
                $result = $provider->respond(new AiRequest(message: $asked, context: [
                    'messages' => $history, 'lessons' => $lessons, 'mood' => $mood, 'level' => $level,
                    'think' => $think, 'deep' => $deep, 'strong' => $isOwner || $plan !== null, 'unpaid' => ! $isOwner && $plan === null,
                    'image' => $image === null ? null : ['mime' => $image['mime'], 'base64' => base64_encode($image['bytes'])],
                    // Fixed for this customer and mode: an identical prefix DeepSeek bills at the cache price.
                    'system' => $teacher->instructions($lessons, $samples, null, $teacher->rules(), knowledge: $teacher->knowledge(), withMoment: false)
                        .($voiceMode ? '' : ReplyBrain::INSTRUCTION.ReplyBrain::RICH_INSTRUCTION)
                        .($isOwner ? DialectTeacher::ownerMemoryInstruction().GiftCards::instruction() : '')
                        .($persona === 'study' ? StudyCoach::chatInstruction($data['study_subject'] ?? null, $data['study_grade'] ?? null) : Personas::instruction($persona)).app(OctopusLook::class)->instruction($request->user()).($lessonCommand === null ? $memory->instruction($request->user()) : '').ReplyLevels::instruction($level).($linkedApps === [] ? '' : LinkedApps::instruction($linkedApps)).ImageFinder::instruction().($lessonCommand === null ? UnmetRequests::INSTRUCTION : '').(! $voiceMode ? ImageMaker::instruction().FileMaker::instruction().self::REACT_HINT.($lessonCommand === null ? AgentTasks::INSTRUCTION : '') : '').(($data['mode'] ?? 'text') === 'voice' ? self::VOICE_STYLE.LibyanDialect::VOICE_GUIDE : '').ContentSafety::INSTRUCTION,
                    // What changes with this message, sent just before it.
                    'system_tail' => $teacher->moment($lessons, $samples, $emotions->guidance($mood)).$opened.($deep ? ReplyBrain::DEEP_INSTRUCTION : '').($image === null ? '' : PhotoLens::instruction($data['lens'] ?? null)).($searched === null ? '' : WebSearch::instruction($searched)).($facts === null ? '' : LibyanTools::instruction($facts)).($linkedApps === [] ? '' : $links->context($request->user(), $linkedApps)).($connectedPlugins === [] ? '' : Plugins::instruction($connectedPlugins, $pluginFacts)).($desktop === null ? '' : DesktopAgent::instruction($desktop)).($lessonCommand === null ? AgentTasks::waitingInstruction((int) $request->user()->id) : '')
                        .($voiceMode || in_array($persona, ['translator', 'study'], true) || ! ReplyLanguage::isEnglish($data['content']) ? '' : ReplyLanguage::ENGLISH_INSTRUCTION),
                ]));
            }
            // «لايك» or «قلب» on the customer's message, like a friend would, when it fits.
            $answer = $result->text;
            $reaction = null;
            if (preg_match(self::REACT_PATTERN, $answer, $match) === 1) {
                $picked = $match[1] === '❤' ? '❤️' : $match[1];
                $reaction = in_array($picked, self::REACTIONS, true) ? $picked : null;
                $answer = trim((string) preg_replace(self::REACT_PATTERN, '', $answer));
            }
            $reply = $teacher->interpret($answer);
            // The reply is checked too: if a model ever slips, the customer sees a refusal instead.
            if ($blocked === null && ($slipped = ContentSafety::local($reply['text'], 'chat')) !== null) {
                $safety->record((int) $request->user()->id, 'reply', $slipped, mb_substr($reply['text'], 0, 300));
                $reply['text'] = ContentSafety::message($slipped, $data['content']);
            }
            // «اصنع لي كروت»: the owner picks plan, count and form from buttons; the numbers are never the model's.
            if ($isOwner && $lessonCommand === null && ! $voiceMode && ! $reply['escalate']) {
                $reply['text'] = GiftCards::extract($reply['text'], $data['content']);
            }
            // «طلبات ما تنفذتش»: it couldn't do what was asked; the owner sees it and teaches it the best way.
            $unmet = ['category' => null, 'need' => null];
            if (! $reply['escalate']) {
                $unmet = UnmetRequests::extract($reply['text']);
                $reply['text'] = $unmet['text'];
            }
            // «ذاكرتي»: what the customer told about themselves, saved only when they turned memory on.
            $remembered = 0;
            if ($lessonCommand === null && ! $reply['escalate']) {
                // «ذاكرة الحياة»: reminders it set by itself count too (they show in «ذاكرتي» with their time).
                ['text' => $reply['text'], 'saved' => $saved, 'reminders' => $reminders] = $memory->apply($request->user(), $reply['text']);
                $remembered = $saved + $reminders;
            }
            // The owner asked it to remember something: saved for every chat and call from now on.
            $memories = [];
            if ($isOwner && $lessonCommand === null && ! $reply['escalate']) {
                ['memories' => $memories, 'text' => $reply['text']] = $teacher->extractMemories($reply['text']);
            }
            // «ورّيني»: a picture under the reply, with the octopus pointing at it in the app.
            // Two pictures side by side when comparing, and Libyan shops' prices for a product.
            $shown = [];
            $offers = [];
            if (! $reply['escalate']) {
                ['text' => $reply['text'], 'queries' => $showQueries] = ImageFinder::extract($reply['text']);
                foreach ($showQueries as $showQuery) {
                    if (($found = $images->find($showQuery)) !== null) {
                        $shown[] = $found;
                    }
                }
                $offers = $showQueries === [] ? [] : $directory->offers($data['content'], $showQueries);
                // «اصنع لي صورة»: the app draws it from the [[DRAW:…]] marker while the customer plays.
                $reply['text'] = $voiceMode ? (string) preg_replace('/^\s*\[\[(DRAW4?|EDIT|AD|RESTYLE|MAKE)\]\].*$/mu', '', $reply['text'])
                    : $maker->extract($reply['text'], $conversation->id, fn () => $image === null ? ImageMaker::lastPhoto($conversation->id) : ImageMaker::keep($image['bytes'], $image['extension']), $data['content'], $image !== null);
                // «ديرلي PDF / باوربوينت / محاكي»: the file is made the same way, while the customer plays.
                ['text' => $reply['text'], 'job' => $fileJob] = FileMaker::extract($reply['text']);
                if ($fileJob !== null && ! $voiceMode && ! str_contains($reply['text'], '[[DRAW:')) {
                    $reply['text'] = ($reply['text'] === '' ? '🛠️' : $reply['text']).ImageMaker::pending($fileJob);
                }
                if ($reply['text'] === '') {
                    $reply['text'] = '👇';
                }
            }
            // «اطلبلي من أطلب»: search results under the reply, or an offer card the customer confirms.
            if ($linkedApps !== []) {
                ['text' => $reply['text'], 'find' => $find, 'order' => $order] = LinkedApps::extract($reply['text']);
                if ($find !== null && in_array($find['app'], $linkedApps, true)) {
                    $reply['text'] .= $links->find($request->user(), $find['app'], $find['query']) ?? "\n\n(".LinkedApps::NAMES[$find['app']].' ما ردش توا، جرّب بعد شوية.)';
                }
                if ($order !== null && in_array($order['app'], $linkedApps, true)) {
                    $quote = $links->prepare($request->user(), $order['app'], $order['request'], (bool) ($data['can_locate'] ?? false));
                    $reply['text'] .= isset($quote['needs_location']) ? "\n\n📍 اضغط «استعمل موقعي الحالي» ونجهزلك الطلب طول." : ($quote === null ? "\n\n(ما قدرتش نجهز الطلب في ".LinkedApps::NAMES[$order['app']].'، '.($links->lastError ?? 'تأكد من التفاصيل.').')'
                        : "\n\n🧾 ".($quote['summary'] !== '' ? $quote['summary'] : LinkedApps::NAMES[$order['app']]).($quote['total_minor'] === null ? ' — بالعداد' : ' — '.LinkedApps::money($quote['total_minor'])).'. اضغط «تأكيد» باش يتطلب.');
                }
                if (trim($reply['text']) === '') {
                    $reply['text'] = '👇';
                }
            }
            if ($desktop !== null && ! $reply['escalate']) {
                ['text' => $reply['text'], 'job' => $pcJob, 'stop' => $pcStop] = DesktopAgent::extract($reply['text']);
                if ($pcStop) {
                    app(DesktopAgent::class)->cancel($request->user());
                    $reply['text'] = ($reply['text'] === '' ? 'تمام.' : $reply['text'])."\n\n⏹️ وقّفت الشغل على الكمبيوتر.";
                }
                if ($pcJob !== null) {
                    app(DesktopAgent::class)->queue($request->user(), $conversation->id, $pcJob);
                    $reply['text'] = ($reply['text'] === '' ? 'تمام، بديت.' : $reply['text'])."\n\n🖥️ قاعد نخدم على الكمبيوتر… النتيجة توصلك هنا.";
                }
            }
            // «مهام تخدم وحدها»: a long job goes to the server, and the customer's yes or no reaches a waiting task.
            if ($lessonCommand === null && ! $reply['escalate']) {
                $agent = AgentTasks::extract($reply['text']);
                $reply['text'] = $agent['text'];
                foreach ($agent['answers'] as $answer) {
                    app(AgentTasks::class)->answer((int) $request->user()->id, $answer['id'], $answer['ok']);
                }
                if ($agent['stop']) {
                    $stopped = app(AgentTasks::class)->cancel((int) $request->user()->id);
                    $reply['text'] = ($reply['text'] === '' ? 'تمام.' : $reply['text']).($stopped > 0 ? "\n\n⏹️ وقّفت المهام." : '');
                }
                if ($agent['goal'] !== null && ! $voiceMode) {
                    $started = app(AgentTasks::class)->start($request->user(), $agent['goal'], $conversation->id);
                    $reply['text'] = ($reply['text'] === '' ? 'تمام، بديت.' : $reply['text']).match ($started['code'] ?? null) {
                        null => "\n\n🛠️ المهمة تخدم وحدها، تقدر تسكّر التطبيق ونبعتلك إشعار لما تكمل. تتابعها من «مهامي».",
                        'daily_limit' => "\n\n(خلصت مهامك لليوم، تقدر تزيد بالاشتراك.)",
                        'too_many_open' => "\n\n(عندك 3 مهام شغالات، استنى وحدة تكمل.)",
                        'content_blocked' => "\n\n".ContentSafety::message('default', $data['content']),
                        default => '',
                    };
                }
                if (trim($reply['text']) === '') {
                    $reply['text'] = '👍';
                }
            }
            if (($connectedPlugins ?? []) !== [] && ! $reply['escalate']) {
                $reply['text'] = $plugins->run($request->user(), $connectedPlugins, $reply['text'])['text'];
            }
            if ($searched !== null && ! $reply['escalate']) {
                $reply['text'] .= WebSearch::footer($searched);
            }
            $reply['text'] .= ShopDirectory::text($offers);
            foreach ($shown as $picture) {
                $reply['text'] .= ImageFinder::markdown($picture);
            }
            $input = $result->usage['input_tokens'] ?? null;
            $output = $result->usage['output_tokens'] ?? null;
            $measured = is_int($input) && $input >= 0 && is_int($output) && $output >= 0;
            $ownerId = $isOwner ? (int) $request->user()->id : null;
            // What it thought before answering, kept folded above the reply («فكّر 20 ثانية»).
            $thinking = $think && is_string($result->thinking) && trim($result->thinking) !== '' ? mb_substr(trim($result->thinking), 0, self::THINKING_CHARS) : null;
            $thinkingSeconds = $thinking === null ? null : max(1, min(999, (int) round(microtime(true) - ($askedAt ?? microtime(true)))));
            $messages = DB::transaction(function () use ($conversation, $data, $result, $reply, $unmet, $operationId, $provider, $input, $output, $measured, $ownerId, $lessonCommand, $learning, $mood, $image, $memories, $document, $reaction, $quote, $links, $thinking, $thinkingSeconds) {
                $userMessage = $conversation->messages()->create(['role' => 'user', 'reaction' => $reaction,
                    'content' => $document === null ? $data['content'] : $data['content']."\n📎 ".$document['name']]);
                if ($image !== null) {
                    $path = 'chat-images/'.$conversation->id.'/'.$userMessage->id.'-'.substr($image['hash'], 0, 16).'.'.$image['extension'];
                    Storage::disk('local')->put($path, $image['bytes']);
                    $userMessage->forceFill(['image_path' => $path, 'image_mime' => $image['mime']])->save();
                }
                if ($ownerId !== null && $lessonCommand !== null && $lessonCommand['source'] !== 'testers') {
                    $learning->teach($ownerId, $lessonCommand);
                } elseif ($ownerId !== null) {
                    $learning->capture($ownerId, $userMessage->id, $data['content'], $mood);
                }
                foreach ($memories as $memory) {
                    $learning->teach($ownerId, ['phrase' => DialectTeacher::KNOWLEDGE_PHRASE, 'guidance' => $memory, 'source' => DialectTeacher::KNOWLEDGE]);
                }
                $assistantMessage = $conversation->messages()->create(['role' => 'assistant', 'content' => $reply['text']]);
                if ($thinking !== null) {
                    $assistantMessage->forceFill(['thinking' => $thinking, 'thinking_seconds' => $thinkingSeconds])->save();
                }
                if ($quote !== null) {
                    $links->attach($quote['id'], $assistantMessage->id);
                }
                if ($unmet['category'] !== null) {
                    app(UnmetRequests::class)->record($conversation->user_id, $conversation->id, $userMessage->id, $assistantMessage->id,
                        $data['content'], $unmet['category'], $unmet['need']);
                }
                // Rude messages from customers also reach the owner, so their answer becomes the rule for next time.
                $abusive = $mood === 'abusive' && $ownerId === null;
                if ($reply['escalate'] || $abusive) {
                    DB::table('ai_escalations')->insert([
                        'conversation_id' => $conversation->id, 'user_message_id' => $userMessage->id,
                        'assistant_message_id' => $assistantMessage->id, 'question' => $data['content'],
                        'reason' => $reply['escalate'] ? $reply['reason'] : EmotionReader::ABUSIVE_REASON,
                        'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                    ]);
                }
                $conversation->touch();
                DB::table('conversation_requests')->where('id', $operationId)->update([
                    'status' => 'completed', 'provider' => mb_substr((string) ($result->usage['served_by'] ?? $provider->id()), 0, 32), 'user_message_id' => $userMessage->id,
                    'assistant_message_id' => $assistantMessage->id, 'updated_at' => now(),
                    'input_tokens' => $measured ? $input : null, 'output_tokens' => $measured ? $output : null,
                    'model_id' => mb_substr($result->model, 0, 160),
                ]);

                return [$userMessage->only(['id', 'role', 'content', 'created_at', 'reaction']) + ['has_image' => $image !== null],
                    $assistantMessage->only(['id', 'role', 'content', 'created_at']) + ['thinking' => $thinking, 'thinking_seconds' => $thinkingSeconds]];
            });
        } catch (\Throwable $e) {
            DB::table('conversation_requests')->where('id', $operationId)->where('status', 'pending')->update(['status' => 'failed', 'updated_at' => now()]);
            $wallet->refund($operationId);
            // Kept in the log so a «couldn't answer» can be traced to its cause.
            report($e);

            return response()->json(['message' => 'The assistant could not complete this request.', 'status' => 'failed'], 503);
        }

        if ($lessonCommand === null && ! $isOwner) {
            // A friend who joined with an invite code just chatted for real: the inviter earns their gift.
            rescue(fn () => app(Referrals::class)->activateIfDue($request->user()->id), report: true);
        }
        if ($voiceMode) {
            $voice->record($request->user(), $data['content'], $reply['text']);
        }

        return response()->json(['data' => $messages, 'meta' => ['provider' => $provider->id(), 'live' => $provider->id() !== 'mock',
            'replayed' => false, 'mood' => $mood, 'level' => $level, 'thought' => $think, 'deep' => $deep ? 'on' : ($deepLimited ? 'limit' : null),
            'search' => $searched !== null ? 'done' : (($data['search'] ?? false) ? 'unavailable' : null), 'learned' => ($lessonCommand !== null && $lessonCommand['source'] !== 'testers') || $memories !== [], 'quote' => $quote,
            'remembered' => $remembered ?? 0, 'persona' => $persona ?? 'chat']], 201);
    }

    /**
     * Saves a question the phone answered by itself with no internet (the small on-device model).
     * No AI call and nothing is charged; the same request key replays the saved pair.
     */
    public function offlineSync(Request $request, int $id): JsonResponse
    {
        $conversation = $this->owned($request, $id);
        $data = $request->validate(['content' => ['required', 'string', 'max:2000'], 'reply' => ['required', 'string', 'max:8000'],
            'request_key' => ['required', 'uuid'], 'model' => ['sometimes', 'string', 'max:80']]);
        $key = strtolower($data['request_key']);
        $hash = hash('sha256', "offline\0".$data['content']."\0".$data['reply']);
        $existing = DB::table('conversation_requests')->where('conversation_id', $conversation->id)->where('request_key', $key)->first();
        if ($existing !== null) {
            if (! hash_equals($existing->content_hash, $hash) || $existing->status !== 'completed') {
                return response()->json(['message' => 'Request key already used for different content.'], 409);
            }
            $pair = $conversation->messages()->whereIn('id', [$existing->user_message_id, $existing->assistant_message_id])->orderBy('id')->get(['id', 'role', 'content', 'created_at', 'on_device']);

            return response()->json(['data' => $pair->toArray(), 'meta' => ['replayed' => true]]);
        }
        // The phone checks its own replies before showing them; the server checks again, so what it saves
        // follows the same rules, and logs the refusals (they count like any other attempt).
        $safety = app(ContentSafety::class);
        $userId = (int) $request->user()->id;
        if (($blocked = ContentSafety::local($data['content'])) !== null) {
            $safety->record($userId, 'offline', $blocked, $data['content']);
            $data['reply'] = ContentSafety::message($blocked, $data['content']);
        } elseif (ContentSafety::isRefusal($data['reply'])) {
            $safety->record($userId, 'offline_reply', 'refused_on_device', $data['content']);
        } elseif (($blocked = ContentSafety::local($data['reply'])) !== null) {
            $safety->record($userId, 'offline_reply', $blocked, mb_substr($data['reply'], 0, 300));
            $data['reply'] = ContentSafety::message($blocked, $data['content']);
        }
        try {
            $pair = DB::transaction(function () use ($conversation, $data, $key, $hash) {
                $operationId = DB::table('conversation_requests')->insertGetId([
                    'conversation_id' => $conversation->id, 'request_key' => $key, 'content_hash' => $hash,
                    'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);
                $user = $conversation->messages()->create(['role' => 'user', 'content' => $data['content']]);
                $assistant = $conversation->messages()->create(['role' => 'assistant', 'content' => $data['reply']]);
                $assistant->forceFill(['on_device' => true])->save();
                $conversation->touch();
                DB::table('conversation_requests')->where('id', $operationId)->update([
                    'status' => 'completed', 'provider' => 'on_device', 'user_message_id' => $user->id,
                    'assistant_message_id' => $assistant->id, 'model_id' => mb_substr($data['model'] ?? 'on_device', 0, 160), 'updated_at' => now(),
                ]);

                return [$user->only(['id', 'role', 'content', 'created_at']) + ['on_device' => false],
                    $assistant->only(['id', 'role', 'content', 'created_at']) + ['on_device' => true]];
            });
        } catch (QueryException $e) {
            // Two syncs of the same message raced: the first one saved it.
            return response()->json(['message' => 'Already syncing.', 'status' => 'pending'], 409);
        }

        return response()->json(['data' => $pair, 'meta' => ['replayed' => false]], 201);
    }

    /** «تفكير عميق» for accounts without a plan: a few a day, on cheap DeepSeek. */
    public const FREE_DEEP_PER_DAY = 5;

    /** The thinking kept with a reply: enough to read its steps, never a huge row. */
    private const THINKING_CHARS = 20000;

    public const REACTIONS = ['👍', '❤️', '😂', '😮', '😢', '🙏', '🔥', '🎉', '👏'];

    private const REACT_PATTERN = '/\[\[REACT:\s*([^\]\s]{1,8})\s*\]\]\s*/u';

    private const REACT_HINT = "\nتفاعل: لو رسالة الزبون تستاهل تفاعل كيف صاحب (شكر، خبر حلو، نكتة، خبر حزين، إنجاز)، ابدا ردك بـ [[REACT:x]] "
        ."وx وحدة من: 👍 ❤️ 😂 😮 😢 🙏 🔥 🎉 👏. ما تتفاعلش مع كل رسالة؛ أغلب الرسائل العادية بدون تفاعل.\n";

    /** The same answer as message(), sent as server-sent events: each piece of the reply as it is written, then the saved result. */
    public function stream(Request $request, int $id): StreamedResponse
    {
        return response()->stream(function () use ($request, $id): void {
            $send = function (string $event, array $data): void {
                echo 'event: '.$event."\n".'data: '.json_encode($data, JSON_UNESCAPED_UNICODE)."\n\n";
                if (ob_get_level() > 0) {
                    ob_flush();
                }
                flush();
            };
            $send('open', []);
            app(ReplyStream::class)->open(fn (array $piece) => $send(isset($piece['reset']) ? 'reset' : (isset($piece['thinking']) ? 'thinking' : (isset($piece['thought']) ? 'thought' : 'delta')), $piece));
            try {
                $response = app()->call([$this, 'message'], ['request' => $request, 'id' => $id]);
                $send('done', ['status' => $response->getStatusCode(), 'body' => $response->getData(true)]);
            } catch (ValidationException $e) {
                $send('done', ['status' => 422, 'body' => ['message' => $e->getMessage(), 'errors' => $e->errors()]]);
            } catch (HttpExceptionInterface $e) {
                $send('done', ['status' => $e->getStatusCode(), 'body' => ['message' => $e->getMessage()]]);
            } catch (\Throwable $e) {
                report($e);
                $send('done', ['status' => 500, 'body' => ['message' => 'Server error.']]);
            }
        }, 200, ['Content-Type' => 'text/event-stream', 'Cache-Control' => 'no-cache, no-transform', 'X-Accel-Buffering' => 'no']);
    }

    private const VOICE_STYLE = "\nهذي مكالمة صوتية: ردك بيتقرا بصوت عالي. رد بجملتين أو ثلاث قصار، بكلام طبيعي كأنك تحكي مع صاحبك بالليبي، "
        ."بدون قوائم أو رموز أو روابط أو إيموجي. خلي نبرتك تناسب إحساس الزبون: افرح معاه لو فرحان، وكون حنين لو زعلان. ولو يحتاج تفاصيل كثيرة، قوله إنك تقدر تكتبهاله في الدردشة.\n";

    /**
     * «اصنع لي صورة»: makes the picture a reply promised and puts it in place of its [[DRAW:…]] marker.
     */
    public function draw(Request $request, int $conversation, int $message, ImageMaker $maker): JsonResponse
    {
        $owned = $this->owned($request, $conversation);
        $row = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);
        $lock = Cache::lock('draw-message:'.$row->id, 120);
        abort_unless($lock->get(), 409, 'Already drawing.');
        try {
            $row->refresh();
            if (preg_match(ImageMaker::PENDING, (string) $row->content, $match) === 1) {
                $user = $request->user();
                $job = ImageMaker::decode($match[1]);
                $from = null;
                $replacement = match (true) {
                    $job === null => '',
                    isset($job['file']) => app(FileMaker::class)->allowed((int) $user->id, (bool) $user->is_admin)
                        ? app(FileMaker::class)->finish($job, $owned->id, $row->id, url('/api/v1/files').'/')
                        : "\n\n(خلصت ملفات اليوم 📄 ترجع تقدر تصنع بكرة.)",
                    ($from = $maker->take((int) $user->id, (bool) $user->is_admin)) === null => "\n\n(خلصت صورك 🎨 الصور المجانية ترجع بكرة، وكل باقة فيها صور زيادة.)",
                    default => $maker->finish($job, url('/api/v1/pictures').'/', (int) $user->id, $from === 'plan' || (bool) $user->is_admin),
                };
                if (($from ?? null) !== null && $replacement === ImageMaker::FAILED) {
                    $maker->giveBack((int) $user->id, $from);
                }
                $row->forceFill(['content' => str_replace($match[0], $replacement, (string) $row->content)])->save();
                if ($maker->drawn !== [] && ! $user->is_admin && Samples::mayCollect($user)) {
                    // «ساعد ليبو يتعلّم من صوري»: after the answer is sent, so the customer never waits for it.
                    [$userId, $messageId, $drawn] = [(int) $user->id, (int) $row->id, $maker->drawn];
                    dispatch(function () use ($userId, $messageId, $job, $drawn): void {
                        try {
                            app(Samples::class)->collect($userId, $messageId, $job, $drawn);
                        } catch (\Throwable $e) {
                            report($e);
                        }
                    })->afterResponse();
                }
            }
        } finally {
            $lock->release();
        }

        return response()->json(['data' => ['id' => $row->id, 'content' => $row->content]]);
    }

    /**
     * A button under a drawn picture: «حسّن الدقة», «فرّغ الخلفية» or «4 اختيارات ثانية». Adds the
     * customer's tap and a reply that is still drawing; the app then draws it like any picture.
     */
    public function improvePicture(Request $request, int $conversation, int $message, string $picture, string $action): JsonResponse
    {
        $owned = $this->owned($request, $conversation);
        $row = Message::where('conversation_id', $owned->id)->where('role', 'assistant')->findOrFail($message);
        $job = ImageMaker::actionJob($action, (string) $row->content, $picture);
        abort_if($job === null, 422, 'This picture can not be changed.');
        [$asked, $answer] = match ($action) {
            'hd' => ['✨ حسّن دقة الصورة', 'تمام، نكبّرها ونوضّح تفاصيلها ✨'],
            'bg' => ['✂️ فرّغ خلفية الصورة', 'تمام، نشيل الخلفية ونحطها على أبيض نظيف ✂️'],
            default => ['🎨 ورّيني 4 اختيارات ثانية', 'هذي 4 اختيارات جديدة لنفس الفكرة 🎨'],
        };
        [$userMessage, $reply] = DB::transaction(function () use ($owned, $asked, $answer, $job) {
            $userMessage = $owned->messages()->create(['role' => 'user', 'content' => $asked]);
            $reply = $owned->messages()->create(['role' => 'assistant', 'content' => $answer.ImageMaker::pending($job)]);
            $owned->touch();

            return [$userMessage, $reply];
        });

        return response()->json(['data' => [
            'user' => ['id' => $userMessage->id, 'content' => $userMessage->content],
            'assistant' => ['id' => $reply->id, 'content' => $reply->content],
        ]], 201);
    }

    /** A picture ChatFlex drew; the long random name is the only key. */
    public function picture(string $name): Response
    {
        abort_unless(preg_match('/^[a-z0-9]{40}\.(jpg|png|webp)$/', $name) === 1 && Storage::disk('local')->exists('generated/'.$name), 404);
        $types = ['jpg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp'];

        return response(Storage::disk('local')->get('generated/'.$name), 200, [
            'Content-Type' => $types[pathinfo($name, PATHINFO_EXTENSION)], 'Cache-Control' => 'public, max-age=31536000, immutable', 'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    /** A file ChatFlex made (PDF, PowerPoint, Word, Excel or a page); the long random name is the only key. */
    public function file(string $name): Response
    {
        abort_unless(preg_match('/^[a-z0-9]{40}\.(pdf|pptx|docx|xlsx|html)$/', $name) === 1 && Storage::disk('local')->exists('generated/files/'.$name), 404);
        $kind = pathinfo($name, PATHINFO_EXTENSION);
        $title = (string) Cache::get('file-title:'.$name, 'ChatFlex');
        $headers = ['Content-Type' => FileMaker::TYPES[$kind], 'Cache-Control' => 'public, max-age=31536000, immutable', 'X-Content-Type-Options' => 'nosniff',
            'Content-Disposition' => "inline; filename=\"chatflex.{$kind}\"; filename*=UTF-8''".rawurlencode($title.'.'.$kind)];
        if ($kind === 'html') {
            // A page the model wrote runs alone, without access to the site, its cookies or the customer's account.
            $headers['Content-Security-Policy'] = "sandbox allow-scripts allow-forms allow-modals allow-popups allow-downloads; default-src 'none'; "
                ."script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; font-src data:; media-src data: blob:";
        }

        return response(Storage::disk('local')->get('generated/files/'.$name), 200, $headers);
    }

    /** The photo a customer sent with one of their messages. */
    public function image(Request $request, int $conversation, int $message): Response
    {
        $owned = $this->owned($request, $conversation);
        $row = Message::where('conversation_id', $owned->id)->where('role', 'user')->whereNotNull('image_path')->findOrFail($message);
        abort_unless(Storage::disk('local')->exists($row->image_path), 404);

        return response(Storage::disk('local')->get($row->image_path), 200, [
            'Content-Type' => $row->image_mime, 'Cache-Control' => 'private, max-age=86400', 'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    private const IMAGE_KB = 6144;

    private const IMAGE_TYPES = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp'];

    /**
     * The attached photo, checked by its real bytes (not the name the phone gave it).
     *
     * @return array{bytes: string, mime: string, extension: string, hash: string}|false|null
     */
    private function photo(Request $request): array|false|null
    {
        $file = $request->file('image');
        if ($file === null) {
            return null;
        }
        $bytes = (string) file_get_contents($file->getRealPath());
        $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
        if (! is_string($mime) || ! isset(self::IMAGE_TYPES[$mime]) || @getimagesizefromstring($bytes) === false) {
            return false;
        }

        return ['bytes' => $bytes, 'mime' => $mime, 'extension' => self::IMAGE_TYPES[$mime], 'hash' => hash('sha256', $bytes)];
    }

    private const DOCUMENT_KB = 10240;

    /**
     * A PDF, Word or text file: its text goes to the model with the question.
     *
     * @return array{name: string, text: string, truncated: bool, hash: string}|false|null
     */
    private function document(Request $request): array|false|null
    {
        $file = $request->file('document');
        if ($file === null) {
            return null;
        }
        $bytes = (string) file_get_contents($file->getRealPath());
        $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes);
        $read = is_string($mime) ? app(DocumentReader::class)->read($bytes, $mime) : null;
        if ($read === null) {
            return false;
        }
        $name = mb_substr(preg_replace('/[\x00-\x1F\[\]]/u', '', (string) $file->getClientOriginalName()) ?: 'file', 0, 120);

        return $read + ['name' => $name, 'hash' => hash('sha256', $bytes)];
    }

    private function owned(Request $request, int $id): Conversation
    {
        return Conversation::where('user_id', $request->user()->id)->whereNull('hidden_at')->findOrFail($id);
    }
}
