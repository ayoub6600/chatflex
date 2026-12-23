<?php

namespace App\Domains\NanoLibo;

use App\Domains\Libo\PiiScrubber;
use App\Domains\Safety\ContentSafety;
use App\Models\User;
use Illuminate\Database\Query\Builder;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Throwable;

/**
 * The pictures «نانو ليبو» may learn from.
 *
 * The owner's uploads enter approved. A customer's picture enters only when that customer turned
 * «ساعد ليبو يتعلّم من صوري» on, and then waits for the owner. It never enters when it was made from
 * a photo, shows a clear face, was not checked by the content check, was drawn by Google's model
 * (Google's terms forbid training on its output), or was rated 👎.
 */
final class Samples
{
    public const CATEGORIES = ['food', 'places', 'clothing', 'ads', 'other'];

    /** Drawing services whose pictures may be used for training. */
    private const ALLOWED_PROVIDERS = ['nano_libo', 'nano_libo_fal', 'cloudflare', 'pollinations'];

    private const PEOPLE = '/\b(man|men|woman|women|person|people|boy|girl|child|children|kids?|baby|face|portrait|selfie|family|couple|bride|groom|guy|lady|grandfather|grandmother|father|mother|doctor|teacher|player|president|actor|singer|crowd)s?\b/i';

    private const KINDS = [
        'food' => '/\b(food|dish|plate|bazeen|bazin|couscous|tea|coffee|bread|sfinz|osban|mbakbaka|pasta|cake|sweets?|dessert|soup|meat|lamb|fish|restaurant|breakfast|dates?|juice|pizza|burger)\b/i',
        'clothing' => '/\b(jard|jird|cloth(?:es|ing)|dress|vest|wrap|cap|shirt|jacket|outfit|robe|scarf|shoes?|costume|embroidered)\b/i',
        'places' => '/\b(medina|tripoli|benghazi|ghadames|leptis|sabratha|acacus|castle|street|alley|beach|sea|desert|mosque|market|souq|city|village|corniche|landscape|mountain|house|building|ruins)\b/i',
        'ads' => '/\b(advert(?:isement|ising)?|ad|poster|banner|flyer|logo|promo(?:tion)?|storefront|shop|store|product)\b/i',
    ];

    /** The owner's Arabic notes, in the words the drawing prompts use. */
    private const GLOSSARY = [
        'بازين' => 'bazeen, barley dough dome in red lamb sauce', 'شاهي' => 'Libyan red tea with thick foam', 'كسكسي' => 'couscous with lamb and chickpeas',
        'سفنز' => 'sfinz, round fried dough', 'عصبان' => 'osban, stuffed lamb sausage', 'مبكبكة' => 'mbakbaka, pasta in spicy red sauce',
        'جرد' => 'jard, long white wool wrap', 'كبوس' => 'kabbous, red felt cap', 'شنة' => 'shanna, black felt cap', 'فرملة' => 'farmla, embroidered vest',
        'رداء' => "rida, women's silk wrap with gold", 'المدينة القديمة' => 'Tripoli old medina', 'السرايا الحمراء' => 'the Red Castle of Tripoli',
        'لبدة' => 'Leptis Magna Roman ruins', 'صبراتة' => 'Sabratha Roman theatre', 'غدامس' => 'Ghadames old mud-brick town', 'أكاكوس' => 'Acacus desert rock arches',
        'طرابلس' => 'Tripoli', 'بنغازي' => 'Benghazi', 'سبها' => 'Sabha', 'مصراتة' => 'Misrata', 'الكورنيش' => 'the corniche', 'سوق' => 'market', 'البحر' => 'the sea',
    ];

    public static function mayCollect(User $user): bool
    {
        return $user->train_consent_at !== null && $user->suspended_at === null && ! self::minor($user->id);
    }

    /** ChatFlex does not ask for a birth date; a school year or a linked parent means under 18. */
    public static function minor(int $userId): bool
    {
        foreach (['study_notes', 'study_quizzes'] as $table) {
            if (self::schoolAccounts($table)->where('user_id', $userId)->exists()) {
                return true;
            }
        }

        return DB::table('study_guardians')->where('student_id', $userId)->exists();
    }

    /** Accounts that study at a school stage in «وضع الدراسة». */
    public static function schoolAccounts(string $table): Builder
    {
        return DB::table($table)->whereNotNull('user_id')->whereIn('grade', ['primary', 'prep', 'sec1', 'sec2', 'sec3'])->select('user_id');
    }

    public function consent(User $user, bool $on): void
    {
        if ($on) {
            $user->forceFill(['train_consent_at' => $user->train_consent_at ?? now(), 'train_consent_withdrawn_at' => null])->save();

            return;
        }
        if ($user->train_consent_at !== null) {
            $user->forceFill(['train_consent_at' => null, 'train_consent_withdrawn_at' => now()])->save();
        }
        $this->forget($user->id);
    }

    /** Removes this customer's pictures from the training folder, with any export that may hold a copy. */
    public function forget(int $userId): void
    {
        $rows = DB::table('nano_libo_samples')->where('user_id', $userId)->where('source', 'customer')->get(['id', 'path']);
        if ($rows->isEmpty()) {
            return;
        }
        DB::table('nano_libo_samples')->whereIn('id', $rows->pluck('id'))->delete();
        Storage::disk('local')->delete($rows->pluck('path')->all());
        Storage::disk('local')->deleteDirectory(Dataset::FOLDER);
    }

    /** The customer rated the reply: 👎 takes its pictures out, another rating is only noted. */
    public function rated(int $messageId, int $rating): void
    {
        $rows = DB::table('nano_libo_samples')->where('message_id', $messageId)->where('source', 'customer');
        if ($rating < 0) {
            Storage::disk('local')->delete((clone $rows)->pluck('path')->all());
            $rows->delete();

            return;
        }
        $rows->update(['rating' => $rating, 'updated_at' => now()]);
    }

    /**
     * Pictures just drawn for a customer; keeps the ones that may be used and returns how many.
     *
     * @param  array<string, mixed>  $job  the drawing job (ImageMaker)
     * @param  list<array{name: string, provider: string}>  $drawn
     */
    public function collect(int $userId, int $messageId, array $job, array $drawn): int
    {
        $user = User::find($userId);
        $prompt = (string) ($job['p'] ?? '');
        // Anything made from a photo or from another picture is personal, and so is its description later.
        if ($user === null || $drawn === [] || ! self::mayCollect($user) || isset($job['src']) || in_array($job['act'] ?? null, ['hd', 'bg'], true)
            || preg_match('/^(Edit this|Redraw this)|reference photo/i', $prompt) === 1
            || ! ContentSafety::imageCheckAvailable() || ContentSafety::local($prompt, 'image') !== null
            || DB::table('message_feedback')->where('message_id', $messageId)->where('rating', '<', 0)->exists()) {
            return 0;
        }
        $caption = self::caption($prompt, $user->name);
        if (mb_strlen($caption) < 8) {
            return 0;
        }
        $category = isset($job['ad']) ? 'ads' : self::category($caption);
        $disk = Storage::disk('local');
        $kept = 0;
        foreach ($drawn as $picture) {
            if (! in_array($picture['provider'], self::ALLOWED_PROVIDERS, true) || ! $disk->exists('generated/'.$picture['name'])) {
                continue;
            }
            $bytes = (string) $disk->get('generated/'.$picture['name']);
            $hash = hash('sha256', $bytes);
            if (DB::table('nano_libo_samples')->where('hash', $hash)->exists() || $this->showsFace($bytes, $prompt)) {
                continue;
            }
            $path = 'nano-libo/customers/'.Str::lower(Str::random(40)).'.'.pathinfo($picture['name'], PATHINFO_EXTENSION);
            // Consent and 👎 are read again under a lock: the customer may have changed their mind meanwhile.
            $kept += DB::transaction(function () use ($user, $messageId, $path, $bytes, $hash, $caption, $category, $disk): int {
                $still = User::whereKey($user->id)->lockForUpdate()->whereNotNull('train_consent_at')->exists();
                if (! $still || DB::table('message_feedback')->where('message_id', $messageId)->where('rating', '<', 0)->exists()) {
                    return 0;
                }
                $disk->put($path, $bytes);
                DB::table('nano_libo_samples')->insert([
                    'source' => 'customer', 'user_id' => $user->id, 'message_id' => $messageId, 'path' => $path, 'hash' => $hash,
                    'caption' => $caption, 'category' => $category, 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);

                return 1;
            });
        }

        return $kept;
    }

    /** The drawing description without names, numbers, emails, links or words quoted from the customer. */
    public static function caption(string $prompt, string $userName = ''): string
    {
        $text = (string) preg_replace('/,?\s*(no text|no letters|no logos|no writing on signs or walls|clean empty space for text at the bottom)\b/i', '', $prompt);
        $text = (string) preg_replace('/(?<!\p{L})["“”«»\'‘][^"“”«»\'’\n]{1,80}["“”«»\'’](?!\p{L})/u', ' ', $text);
        $text = (string) preg_replace('/\b(named|called|Mr\.?|Mrs\.?|Ms\.?|Dr\.?|Doctor|Captain|Sheikh)\s+(?:al-|el-)?\p{Lu}[\p{L}\'’-]+(?:\s+(?:al-|el-)?\p{Lu}[\p{L}\'’-]+){0,3}/u', ' ', $text);
        $text = (string) preg_replace('/(?<!\p{L})(اسمه|اسمها|الدكتور|الدكتورة|الأستاذ|السيد|الحاج)\s+\p{Arabic}+(\s+\p{Arabic}+)?/u', ' ', $text);
        $text = (new PiiScrubber([$userName]))->scrub($text);
        // A caption with «[اسم]» in it would teach the model to draw brackets.
        $text = (string) preg_replace('/\[[^\]]{1,20}\]/u', ' ', $text);
        $text = (string) preg_replace('/\s+([,.])/u', '$1', (string) preg_replace('/\s+/u', ' ', $text));
        $text = (string) preg_replace('/([,.])(\s*[,.])+/u', '$1', $text);

        return trim(mb_substr($text, 0, 500), " ,.;:-\n");
    }

    /** What an owner's upload is called in training: its kind, and the note in the words prompts use. */
    public static function ownerCaption(string $category, string $note): string
    {
        $kind = ['food' => 'Libyan food', 'places' => 'a place in Libya', 'clothing' => 'traditional Libyan clothing', 'ads' => 'a Libyan shop or advertisement'][$category] ?? 'Libya';
        $words = [];
        foreach (self::GLOSSARY as $arabic => $english) {
            if (str_contains($note, $arabic)) {
                $words[] = $english;
            }
        }
        $english = self::caption((string) preg_replace('/\p{Arabic}+/u', ' ', $note));

        return implode(', ', array_filter(['photo of '.$kind, ...$words, $english]));
    }

    public static function category(string $caption): string
    {
        foreach (self::KINDS as $category => $pattern) {
            if (preg_match($pattern, $caption) === 1) {
                return $category;
            }
        }

        return 'other';
    }

    /** True unless a model that can see says there is no clear face; without one, people are left out. */
    private function showsFace(string $bytes, string $prompt): bool
    {
        $key = trim((string) config('chatflex.speech.gemini.key', ''));
        if ($key === '') {
            return preg_match(self::PEOPLE, $prompt) === 1;
        }
        try {
            $response = Http::withHeaders(['x-goog-api-key' => $key])->acceptJson()->asJson()->connectTimeout(4)->timeout(15)
                ->post(config('chatflex.live.base_url').'/v1beta/models/'.config('chatflex.vision.gemini_model').':generateContent', [
                    'contents' => [['role' => 'user', 'parts' => [
                        ['text' => 'Does this picture show a clear, recognisable, photo-like human face, or any famous person? Answer with exactly one word: YES or NO.'],
                        ['inline_data' => ['mime_type' => (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes), 'data' => base64_encode($bytes)]],
                    ]]],
                    'generationConfig' => ['maxOutputTokens' => 8, 'temperature' => 0],
                ]);

            return ! ($response->successful() && str_starts_with(strtoupper(trim((string) $response->json('candidates.0.content.parts.0.text', ''))), 'NO'));
        } catch (Throwable) {
            return true;
        }
    }
}
