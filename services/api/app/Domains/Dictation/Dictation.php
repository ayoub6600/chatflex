<?php

namespace App\Domains\Dictation;

use App\Domains\Ai\Search\WebSearch;
use App\Domains\Ai\Streaming\OpenAiChat;
use App\Domains\Monitoring\DeepSeekBudget;
use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Schema;
use RuntimeException;
use Throwable;

/**
 * Voice typing that gets Libyan Arabic right: a strong engine hears each phrase
 * (Whisper large v3 on Groq, OpenAI, or Gemini), the dialect dictionary fixes
 * known slips, and a short pass at the end cleans what is left and marks the
 * words it is not sure about.
 */
final class Dictation
{
    public const MAX_BYTES = 3 * 1024 * 1024;

    public const CACHE_KEY = 'dictation-words-v1';

    /** Everyday Libyan words and places, so the engine writes them the Libyan way. */
    public const HINT = 'حكي ليبي: توّا، باهي، هلبة، شن، شنو، علاش، وين، كيف حالك، نبّي، تبّي، زوز، مزبوط، '
        .'هكي، شوية، يعطيك الصحة، مرحبتين، إن شاء الله، ڨدّاش، دينار، طرابلس، بنغازي، مصراتة، الزاوية، '
        .'سبها، البيضاء، درنة، طبرق، زليتن، غريان، الخمس، سرت، أجدابيا، ترهونة، صبراتة، زوارة.';

    /** Spellings every engine gets wrong in the same way. */
    private const FIXES = [
        'انشاء الله' => 'إن شاء الله',
        'ان شاء الله' => 'إن شاء الله',
        'انشالله' => 'إن شاء الله',
        'مصراته' => 'مصراتة',
        'بنغازى' => 'بنغازي',
        'الزاويه' => 'الزاوية',
        'صبراته' => 'صبراتة',
        'زواره' => 'زوارة',
        'ترهونه' => 'ترهونة',
        'البيضا' => 'البيضاء',
        'درنه' => 'درنة',
        'اجدابيا' => 'أجدابيا',
    ];

    /** What Whisper invents when it hears breathing or silence. */
    private const PHANTOMS = [
        'اشتركوا في القناة', 'اشترك في القناة', 'شكرا للمشاهدة', 'شكراً للمشاهدة', 'شكرا على المشاهدة',
        'ترجمة نانسي قنقر', 'نانسي قنقر', 'موسيقى', 'سبحان الله', 'لا تنسوا الاشتراك', 'thanks for watching',
        'thank you for watching', 'you', 'تابعونا',
    ];

    /** Which engine this account gets, or null to keep the phone's own recognizer. */
    public function engine(User $user): ?string
    {
        if ($this->groqKey() !== '') {
            return 'groq';
        }
        if ($this->openAiKey() !== '') {
            return 'openai';
        }

        return app(WebSearch::class)->allowed($user) ? 'gemini' : null;
    }

    public function polishes(): bool
    {
        return (bool) config('chatflex.dictation.polish', true) && trim((string) config('chatflex.deepseek.api_key', '')) !== '';
    }

    /** Seconds of speech left today (null = no limit). */
    public function secondsLeft(User $user): ?int
    {
        if ($user->is_admin) {
            return null;
        }

        return max(0, (int) config('chatflex.dictation.daily_seconds') - (int) Cache::get($this->dayKey($user), 0));
    }

    public function spend(User $user, int $seconds): void
    {
        $key = $this->dayKey($user);
        Cache::add($key, 0, now()->addDays(2));
        Cache::increment($key, max(1, $seconds));
    }

    /** One phrase of speech to text. $before is what was already written, so the phrase follows it. */
    public function transcribe(User $user, string $bytes, string $mime, string $language, string $before = ''): string
    {
        $engine = $this->engine($user) ?? throw new RuntimeException('dictation_unavailable');
        $prompt = $this->prompt($before);
        $text = match ($engine) {
            'groq' => $this->whisper('https://api.groq.com/openai/v1/audio/transcriptions', $this->groqKey(),
                (string) config('chatflex.dictation.groq_model'), $bytes, $language, $prompt),
            'openai' => $this->whisper('https://api.openai.com/v1/audio/transcriptions', $this->openAiKey(),
                (string) config('chatflex.dictation.openai_model'), $bytes, $language, $prompt),
            default => $this->gemini($bytes, $mime, $before),
        };

        return $this->clean($text);
    }

    /**
     * The pass after ✓: fixes clear mishearings and spelling, adds light punctuation, keeps
     * the Libyan words, and lists the words it still doubts.
     *
     * @return array{text: string, unsure: list<string>}
     */
    public function polish(string $text, string $phone = ''): array
    {
        $text = $this->applyWords(trim($text));
        if ($text === '' || ! $this->polishes()) {
            return ['text' => $text, 'unsure' => []];
        }
        $known = implode('، ', array_slice($this->knownWords(), 0, 80));
        $system = "إنت مصحّح إملاء صوتي لتطبيق ليبي. يجيك نص طلع من التعرّف على الكلام، فيه أخطاء سمع.\n"
            ."- صلّح بس الأخطاء الواضحة: كلمة انسمعت غلط، همزات، تاء مربوطة، مسافات، كلمات ملزوقة.\n"
            ."- حط علامات ترقيم خفيفة (، . ؟) وين واضحة.\n"
            ."- ممنوع تحوّل الليبي لفصحى: «توّا، باهي، هلبة، شن، نبّي، علاش، زوز» تقعد كيف هي.\n"
            ."- ممنوع تزيد ولا تنقص معنى، ولا تجاوب على الكلام، ولا تلخّص. لو النص سؤال، خليه سؤال.\n"
            ."- الكلمات الإنجليزية تقعد بحروفها اللاتينية. السطور الجديدة تقعد كيف هي.\n"
            .($known !== '' ? "- كلمات تنكتب هكي بالضبط: {$known}.\n" : '')
            .'- رجّع JSON بس: {"text": "النص المصلّح", "unsure": ["كلمات من النص المصلّح مش متأكد منها، 3 بالكثير"]}';
        $user = "النص:\n{$text}".($phone !== '' && $phone !== $text ? "\n\nسماع ثاني من التلفون (ممكن يساعد في كلمة):\n{$phone}" : '');
        try {
            $reply = OpenAiChat::call('https://api.deepseek.com/chat/completions', (string) config('chatflex.deepseek.api_key'), [
                'model' => (string) config('chatflex.deepseek.model', 'deepseek-flash'),
                'messages' => [['role' => 'system', 'content' => $system], ['role' => 'user', 'content' => $user]],
                'max_tokens' => min(2048, 200 + mb_strlen($text) * 2),
                'temperature' => 0,
                'response_format' => ['type' => 'json_object'],
                'thinking' => ['type' => 'disabled'],
            ], 20);
            DeepSeekBudget::record((string) config('chatflex.deepseek.model', 'deepseek-flash'), $reply['input'], $reply['output']);
            $json = json_decode(trim(preg_replace('/^```(?:json)?|```$/m', '', $reply['text'])), true);
            $fixed = is_array($json) && is_string($json['text'] ?? null) ? trim($json['text']) : '';
            // A «fix» that is much shorter or longer answered instead of fixing: keep the original.
            $ratio = mb_strlen($fixed) / max(1, mb_strlen($text));
            if ($fixed === '' || $ratio < .6 || $ratio > 1.5) {
                return ['text' => $text, 'unsure' => []];
            }
            $fixed = $this->applyWords($fixed);
            $unsure = array_values(array_slice(array_filter(
                array_map(fn ($word) => is_string($word) ? trim($word) : '', (array) ($json['unsure'] ?? [])),
                fn ($word) => $word !== '' && mb_strlen($word) <= 40 && str_contains($fixed, $word),
            ), 0, 3));

            return ['text' => $fixed, 'unsure' => $unsure];
        } catch (Throwable) {
            return ['text' => $text, 'unsure' => []];
        }
    }

    /** A customer fixed a word after dictation: kept for the owner to approve. */
    public function learn(User $user, string $heard, string $written): void
    {
        $heard = trim($heard);
        $written = trim($written);
        if ($heard === '' || $written === '' || $heard === $written || ! Schema::hasTable('dictation_words')) {
            return;
        }
        $row = DB::table('dictation_words')->where('heard', $heard)->where('written', $written)->first();
        if ($row) {
            DB::table('dictation_words')->where('id', $row->id)->update(['times' => $row->times + 1, 'updated_at' => now()]);

            return;
        }
        if (DB::table('dictation_words')->count() >= 5000) {
            return;
        }
        DB::table('dictation_words')->insert([
            'heard' => $heard, 'written' => $written, 'active' => (bool) $user->is_admin,
            'source' => $user->is_admin ? 'owner' : 'customer', 'user_id' => $user->id,
            'created_at' => now(), 'updated_at' => now(),
        ]);
        self::forget();
    }

    public static function forget(): void
    {
        Cache::forget(self::CACHE_KEY);
    }

    /** @return list<array{heard: ?string, written: string}> the owner's active entries */
    public function words(): array
    {
        return Cache::rememberForever(self::CACHE_KEY, function (): array {
            if (! Schema::hasTable('dictation_words')) {
                return [];
            }

            return DB::table('dictation_words')->where('active', true)->orderByDesc('times')->limit(2000)
                ->get(['heard', 'written'])->map(fn ($row) => ['heard' => $row->heard, 'written' => $row->written])->all();
        });
    }

    /** Built-in fixes, then the owner's dictionary; whole words only. */
    public function applyWords(string $text): string
    {
        $swaps = self::FIXES;
        foreach ($this->words() as $word) {
            if ($word['heard'] !== null && $word['heard'] !== '') {
                $swaps[$word['heard']] = $word['written'];
            }
        }
        // Longest first, so «ان شاء الله» wins over a shorter entry inside it.
        uksort($swaps, fn ($a, $b) => mb_strlen($b) <=> mb_strlen($a));
        foreach ($swaps as $heard => $written) {
            $text = preg_replace('/(?<![\p{L}\p{M}])'.preg_quote($heard, '/').'(?![\p{L}\p{M}])/u', $written, $text) ?? $text;
        }

        return $text;
    }

    /** Words the engine should spell exactly this way. @return list<string> */
    public function knownWords(): array
    {
        return array_values(array_unique(array_map(fn ($word) => $word['written'], $this->words())));
    }

    private function prompt(string $before): string
    {
        $owner = implode('، ', array_slice($this->knownWords(), 0, 25));
        $tail = mb_substr(trim($before), -160);

        return trim(self::HINT.($owner !== '' ? ' '.$owner.'.' : '').($tail !== '' ? ' '.$tail : ''));
    }

    private function clean(string $text): string
    {
        $text = trim(preg_replace('/\s+/u', ' ', $text) ?? '');
        $bare = preg_replace('/^[\s.،!؟?…]+|[\s.،!؟?…]+$/u', '', mb_strtolower($text)) ?? '';
        foreach (self::PHANTOMS as $phantom) {
            if ($bare === mb_strtolower($phantom)) {
                return '';
            }
        }
        // The hint sometimes comes back on its own when nothing was said.
        if ($bare !== '' && str_contains(self::HINT, $bare) && mb_strlen($bare) > 25) {
            return '';
        }

        return $this->applyWords($text);
    }

    private function whisper(string $url, string $key, string $model, string $bytes, string $language, string $prompt): string
    {
        try {
            $response = Http::withToken($key)->acceptJson()->connectTimeout(5)->timeout(30)
                ->attach('file', $bytes, 'phrase.wav')
                ->post($url, array_filter([
                    'model' => $model,
                    'language' => in_array($language, ['ar', 'en'], true) ? $language : 'ar',
                    'prompt' => $prompt,
                    'response_format' => 'json',
                    'temperature' => '0',
                ]));
        } catch (Throwable) {
            throw new RuntimeException('dictation_failed');
        }
        if (! $response->successful()) {
            throw new RuntimeException($response->status() === 429 ? 'dictation_busy' : 'dictation_failed');
        }

        return (string) $response->json('text', '');
    }

    private function gemini(string $bytes, string $mime, string $before): string
    {
        $instruction = 'اكتب الكلام اللي في التسجيل هذا حرف بحرف بنفس لغته ولهجته (غالبًا ليبي). '
            .'ما تحوّلش الليبي لفصحى، والكلمات الإنجليزية بحروفها اللاتينية. ما تزيد شي: لا شرح ولا رد. '
            .'لو مافيش كلام، رجّع نص فاضي. '.self::HINT
            .($before !== '' ? ' اللي قبله: '.mb_substr($before, -160) : '');
        try {
            $response = Http::withHeaders(['x-goog-api-key' => app(WebSearch::class)->key()])->acceptJson()->asJson()
                ->connectTimeout(5)->timeout(30)->withOptions(['allow_redirects' => false])
                ->post(config('chatflex.live.base_url').'/v1beta/models/'.config('chatflex.search.model').':generateContent', [
                    'contents' => [['role' => 'user', 'parts' => [
                        ['text' => $instruction],
                        ['inline_data' => ['mime_type' => $mime, 'data' => base64_encode($bytes)]],
                    ]]],
                    'generationConfig' => ['temperature' => 0],
                ]);
        } catch (Throwable) {
            throw new RuntimeException('dictation_failed');
        }
        if (! $response->successful()) {
            throw new RuntimeException($response->status() === 429 ? 'dictation_busy' : 'dictation_failed');
        }

        return implode(' ', array_filter(array_map(
            fn ($part) => is_array($part) && is_string($part['text'] ?? null) ? $part['text'] : null,
            (array) $response->json('candidates.0.content.parts', [])
        )));
    }

    private function dayKey(User $user): string
    {
        return 'dictation-seconds:'.$user->id.':'.now('Africa/Tripoli')->toDateString();
    }

    private function groqKey(): string
    {
        return trim((string) config('chatflex.dictation.groq_key', ''));
    }

    private function openAiKey(): string
    {
        return trim((string) config('chatflex.openai.api_key', ''));
    }
}
