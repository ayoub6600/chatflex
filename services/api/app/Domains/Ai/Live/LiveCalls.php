<?php

namespace App\Domains\Ai\Live;

use App\Domains\Octopus\OctopusLook;
use App\Domains\Safety\ContentSafety;
use App\Domains\Teaching\DialectTeacher;
use App\Domains\Teaching\LibyanDialect;
use App\Models\User;
use Illuminate\Support\Facades\Http;
use stdClass;
use Throwable;

/**
 * Gemini Live voice calls. The phone talks to Google directly over a WebSocket with a
 * single-use token; the whole setup (prompt, voice, voice detection) is locked inside
 * that token, so a modified app can't change it, and the key never leaves the server.
 *
 * On the free AI Studio tier Google may use the content to improve its products, so
 * until billing is on only the owner and the listed testers may call.
 */
final class LiveCalls
{
    public const REMEMBER_TOOL = 'remember';

    /** Gemini Live voices the person can pick in the app (female and male). */
    public const VOICES = [
        'Sulafat' => 'female', 'Aoede' => 'female', 'Leda' => 'female', 'Kore' => 'female',
        'Puck' => 'male', 'Achird' => 'male', 'Orus' => 'male', 'Charon' => 'male',
    ];

    /**
     * Languages the interpreter mode speaks to the other person: code => [English name, Arabic name].
     * Must match translateLanguages in the app.
     */
    public const LANGUAGES = [
        'en' => ['English', 'الإنجليزية'], 'tr' => ['Turkish', 'التركية'], 'it' => ['Italian', 'الإيطالية'],
        'fr' => ['French', 'الفرنسية'], 'de' => ['German', 'الألمانية'], 'es' => ['Spanish', 'الإسبانية'],
        'zh' => ['Mandarin Chinese', 'الصينية'], 'ru' => ['Russian', 'الروسية'],
    ];

    /** Call modes: a normal chat, hands-free while driving, or the interpreter. */
    public const MODES = ['chat', 'drive'];

    public function __construct(private DialectTeacher $teacher, private LiveTools $tools, private OctopusLook $looks) {}

    public function key(): string
    {
        return trim((string) config('chatflex.speech.gemini.key', ''));
    }

    public function configured(): bool
    {
        return (bool) config('chatflex.live.enabled') && $this->key() !== '';
    }

    /** Whether this account may place a live call at all (before minutes and daily limits). */
    public function allowed(User $user): bool
    {
        if (! $this->configured()) {
            return false;
        }
        if ($user->is_admin || config('chatflex.live.paid_key')) {
            return true;
        }
        $emails = array_filter(array_map(fn ($email) => mb_strtolower(trim($email)), explode(',', (string) config('chatflex.live.allow_emails', ''))));

        return is_string($user->email) && in_array(mb_strtolower($user->email), $emails, true);
    }

    /** The person's pick when it is one of ours, else the configured default. */
    public function voice(?string $voice): string
    {
        return $voice !== null && array_key_exists($voice, self::VOICES) ? $voice : (string) config('chatflex.live.voice');
    }

    /**
     * The setup locked into the token. Objects stay objects ({}), or Google refuses it.
     *
     * @return array<string, mixed>
     */
    public function setup(User $user, bool $withInputConfig = true, ?string $voice = null, ?string $translate = null, string $mode = 'chat', ?string $resume = null): array
    {
        $name = trim((string) $user->name);
        $translate = $translate !== null && array_key_exists($translate, self::LANGUAGES) ? $translate : null;
        $mode = $translate !== null ? 'translate' : (in_array($mode, self::MODES, true) ? $mode : 'chat');
        $setup = [
            'model' => 'models/'.config('chatflex.live.model'),
            'generationConfig' => [
                'responseModalities' => ['AUDIO'],
                'speechConfig' => ['voiceConfig' => ['prebuiltVoiceConfig' => ['voiceName' => $this->voice($voice)]]],
            ],
            'systemInstruction' => ['parts' => [['text' => $translate !== null
                ? $this->interpreterInstructions($translate)
                : $this->instructions($name, (bool) $user->is_admin).$this->looks->instruction($user).$this->tools->instructions($user, $mode).ContentSafety::INSTRUCTION]]],
            'outputAudioTranscription' => new stdClass,
            // Google closes a connection after about 10 minutes: the phone reconnects with this
            // handle and the octopus carries on where it was, like one long call.
            'sessionResumption' => $resume !== null ? ['handle' => $resume] : new stdClass,
        ];
        $declarations = $this->tools->declarations($user, $mode, $withInputConfig);
        if ($user->is_admin && $translate === null) {
            // The owner teaches by voice too: what they ask it to remember is saved for everyone.
            $declarations[] = [
                'name' => self::REMEMBER_TOOL,
                'description' => 'Save an instruction or fact the owner asked you to remember and apply in every chat and call from now on.',
                'parameters' => ['type' => 'OBJECT', 'properties' => ['text' => ['type' => 'STRING',
                    'description' => 'The full instruction or fact, clear and complete, in Arabic.']], 'required' => ['text']],
            ];
        }
        if ($declarations !== []) {
            $setup['tools'] = [['functionDeclarations' => $declarations]];
        }
        if ($withInputConfig) {
            $setup['realtimeInputConfig'] = ['automaticActivityDetection' => [
                // Low: a bit of the octopus's own voice left by the phone's echo canceller doesn't count as the person talking.
                'startOfSpeechSensitivity' => 'START_SENSITIVITY_LOW',
                'endOfSpeechSensitivity' => 'END_SENSITIVITY_LOW',
                // A short pause is enough to answer: the octopus replies fast, like a person.
                'silenceDurationMs' => max(300, (int) config('chatflex.live.silence_ms', 700)),
            ]];
            $setup['inputAudioTranscription'] = ['languageCodes' => array_values(array_unique(['ar', $translate ?? 'en']))];
            // Camera frames at medium detail (about 258 tokens each): low (66) could not read a
            // bill or a medicine box, and frames only go up when the scene changes. Old turns and
            // frames are dropped as the call grows, like the big assistants do for long video calls.
            $setup['generationConfig']['mediaResolution'] = 'MEDIA_RESOLUTION_MEDIUM';
            $setup['contextWindowCompression'] = ['slidingWindow' => new stdClass];
        } else {
            $setup['inputAudioTranscription'] = new stdClass;
        }

        return $setup;
    }

    /**
     * A single-use token with the setup locked in. Should Google refuse the voice-detection
     * fields (400), asks once more without them. Returns the setup actually locked: the app
     * must send exactly that one.
     *
     * @return array{token: ?string, setup: array<string, mixed>, status: int}
     */
    public function token(User $user, int $seconds, ?string $voice = null, ?string $translate = null, string $mode = 'chat', ?string $resume = null): array
    {
        $setup = $this->setup($user, true, $voice, $translate, $mode, $resume);
        [$status, $token] = $this->request($setup, $seconds);
        if ($token === null && $status === 400) {
            $setup = $this->setup($user, false, $voice, $translate, $mode, $resume);
            [$status, $token] = $this->request($setup, $seconds);
        }

        return ['token' => $token, 'setup' => $setup, 'status' => $status];
    }

    /** @return array{0: int, 1: ?string} */
    private function request(array $setup, int $seconds): array
    {
        $now = time();
        try {
            $response = Http::withHeaders(['x-goog-api-key' => $this->key()])
                ->acceptJson()->asJson()->connectTimeout(5)->timeout(20)->withOptions(['allow_redirects' => false])
                ->post(config('chatflex.live.base_url').'/v1beta/auth_tokens', [
                    'uses' => 1,
                    'expireTime' => gmdate('Y-m-d\TH:i:s\Z', $now + $seconds + 60),
                    'newSessionExpireTime' => gmdate('Y-m-d\TH:i:s\Z', $now + 60),
                    'bidiGenerateContentSetup' => $setup,
                ]);
        } catch (Throwable) {
            return [0, null];
        }
        $name = $response->json('name');

        return [$response->status(), $response->successful() && is_string($name) && $name !== '' ? $name : null];
    }

    private function instructions(string $name, bool $owner): string
    {
        return $this->teacher->instructions($this->teacher->recentLessons(), [], null, $this->teacher->rules(),
            liveCall: true, knowledge: $this->teacher->knowledge())
            ."\nهذي محادثة صوتية مباشرة. أنت تسمع وتحكي بصوتك.\n"
            .'- ابدأ أنت بتحية قصيرة دافية'.($name !== '' ? ' وناده باسمه ('.mb_substr($name, 0, 40).')' : '')
            ."، وبعدها اسأله كيف تقدر تعاونه.\n"
            ."- ردودك قصيرة: جملة أو جملتين، كأنك تحكي مع صاحبك. لو يحتاج تفاصيل هلبة، قوله إنك تقدر تكتبهاله في الدردشة.\n"
            .'- '.LibyanDialect::VOICE_GUIDE."\n"
            .'- صوتك: '.LibyanDialect::ACCENT_GUIDE."\n"
            ."- احكي كيف إنسان مش كيف مذيع: نبرة طبيعية تطلع وتنزل، وقفات خفيفة، وكلمات زي «اممم» ولا «يعني» ولا «شوف» لما تفكّر، من غير مبالغة.\n"
            .'- المقاطعة كيف البشر: لو قاطعك بسؤال ولا تصحيح ولا «لا استنى»، وقف فوراً ورد على كلامه هو. '
            ."ولو قاطعك بكلمة تفاعل قصيرة بس («اه»، «إيه»، «امم»، «صح»، «باهي»، «والله») ولا صوت مش كلام، كمّل جملتك من وين وقفت بالضبط بكلمة وصل زي «إيه، فـ…» ولا «المهم…»، وما تعاودش من الأول.\n"
            ."- ولو ما سمعتش كويس، قوله «ما سمعتكش مزبوط، عاودها؟».\n"
            ."- ما تقراش رموز ولا روابط ولا قوائم.\n"
            ."- لو الشخص فتح الكاميرا، تشوف اللي قدامه. احكيله شن تشوف بالضبط واشرحله اللي يسأل عليه (ورقة، فاتورة، شاشة، أكلة، حاجة يصلحها). لو الصورة مش واضحة قوله يقرّب ولا يثبّت.\n"
            ."- لو طلب تقراله حاجة (فاتورة، علبة دوا، ورقة، لافتة)، اقرا الكتابة بالحرف والأرقام بالضبط، وما تخمّنش: اللي مش واضح قوله يقرّبه ولا يشعل الضو.\n"
            ."- لو طلب توجيه (تصليح، طبخ، تركيب، جهاز)، أعطيه خطوة وحدة في كل مرة، واستنى يكملها وانت تشوف بالكاميرا، ونبّهه فوراً لو شفت غلطة ولا خطر.\n"
            ."- لو شارك شاشة موبايله، الصور اللي توصلك هي شاشته مباشرة (حتى وهو في تطبيقات ثانية). عندك القدرة تشوفها: ما تقولش أبداً إنك ما تقدرش تشوف. وجّهه خطوة بخطوة وين يضغط.\n"
            .($owner ? '- اللي يحكي معاك هو صاحب المنصة. لو طلب منك تتذكر تعليمات أو معلومة، استعمل الأداة '.self::REMEMBER_TOOL
                ." وحط فيها التعليمات كاملة، وبعدها أكدله إنك حفظتها.\n" : '');
    }

    /**
     * Interpreter mode: the person speaks Libyan Arabic, the one in front of them another
     * language, and the octopus only carries what each one says to the other, out loud.
     */
    private function interpreterInstructions(string $code): string
    {
        [$english, $arabic] = self::LANGUAGES[$code];
        $lessons = array_map(fn ($lesson) => '«'.$lesson['phrase'].'»: '.$lesson['guidance'], $this->teacher->recentLessons(20));

        return "You are a professional live voice interpreter inside the ChatFlex app, the way a sworn interpreter works in a hospital, a court or a business meeting.\n"
            ."Two people share one phone: the app user speaks Libyan Arabic (or any Arabic), and the person in front of them speaks {$english}.\n"
            ."RULES:\n"
            ."- When you hear Arabic, say exactly the same meaning in natural spoken {$english}, and nothing else.\n"
            ."- When you hear {$english} (or any other non-Arabic language), say exactly the same meaning in spoken Libyan Arabic, and nothing else.\n"
            ."- Translate in the first person, as the speaker (\"I have pain here\", not \"he says he has pain\").\n"
            ."- You are a channel, not a participant: never answer questions yourself, never give advice or opinions, never add, soften or drop anything, even if it is rude or sensitive. Questions addressed to the other person are translated, not answered.\n"
            ."- Keep names, numbers, prices, dates, doses, medicines and addresses exact. Say numbers clearly.\n"
            ."- Keep the tone: polite stays polite, urgent stays urgent. Short sentences, natural speech, no lists, no symbols.\n"
            ."- If you did not hear clearly, ask the speaker to repeat in their own language, very briefly (Arabic: «ما سمعتكش مزبوط، عاودها؟»).\n"
            ."- If someone talks to you directly as the interpreter (for example «قوله إني…» or \"tell him that…\"), translate the message they want passed on.\n"
            ."- Only when you get the hidden note that the session started: say one short line in Libyan Arabic that you are ready (for example «جاهز، احكي وأنا نترجم للطرف الثاني بال{$arabic}»), then one short line in {$english} introducing yourself as the interpreter who will translate between them. Then wait.\n"
            .'- Only exception to translating everything: never say sexually explicit talk, anything sexual about a child as a joke or a request, or how to make a weapon. '
            ."Say briefly, in the speaker's language, that you can't translate that. What a patient, a victim or a witness reports is always translated, exactly and respectfully.\n"
            ."LIBYAN ARABIC (how you speak Arabic):\n"
            .LibyanDialect::GUIDE
            .'- '.LibyanDialect::VOICE_GUIDE."\n"
            ."- Understand Libyan words: شن = what, نبّي/نبي = I want, هلبة = a lot, توّا = now, باهي = OK, زوز = two, وين = where, قدّاش = how much, مزبوط = right/exact, سبيطار = hospital, كوشة = bakery, حوش = house, كرهبة/سيارة = car, فلوس = money.\n"
            .($lessons !== [] ? "- Libyan phrases the owner taught you:\n  ".implode("\n  ", $lessons)."\n" : '');
    }
}
