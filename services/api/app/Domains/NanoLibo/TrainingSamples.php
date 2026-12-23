<?php

namespace App\Domains\NanoLibo;

use App\Domains\Libo\PiiScrubber;
use App\Domains\Safety\ContentSafety;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Throwable;

/**
 * «ساعد ليبو يتعلّم من صوري»: pictures Libo drew for a customer who turned this on are kept,
 * apart from the chat, as possible training pictures for Nano Libo.
 *
 * Nothing is kept unless the customer agreed (off by default), and never: a visitor's or a likely
 * minor's pictures, anything made from a photo the customer sent (their own pictures, real faces),
 * a picture the content check refused, or a reply the customer gave 👎. Captions lose names, phones
 * and emails. Every picture then waits for the owner's review, and turning the setting off deletes
 * all of that customer's pictures here.
 */
final class TrainingSamples
{
    public const FOLDER = 'nano-libo/samples/';

    /** School stages of «وضع الدراسة»: someone studying at one of them is treated as under 18. */
    private const SCHOOL_GRADES = ['primary', 'prep', 'sec1', 'sec2', 'sec3'];

    /** Words that point at a real, named or photographed person rather than an invented one. */
    private const REAL_PERSON = '/\b(reference (photo|image|picture)|this exact (person|photo|picture)|same (man|woman|person|boy|girl|face)|selfie|my (face|photo|picture|son|daughter|wife|husband|mother|father|brother|sister|friend)|portrait of (mr|mrs|dr|sheikh|president|king|queen)\b|celebrity|famous (actor|actress|singer|player|person))/i';

    /** @return array{enabled: bool, since: string|null, pictures: int} */
    public function state(User $user): array
    {
        return [
            'enabled' => $user->train_consent_at !== null,
            'since' => $user->train_consent_at?->toIso8601String(),
            'pictures' => DB::table('nano_libo_samples')->where('user_id', $user->id)->where('status', '!=', 'rejected')->count(),
        ];
    }

    public function agree(User $user): void
    {
        if ($user->train_consent_at === null) {
            $user->forceFill(['train_consent_at' => now()])->save();
        }
    }

    /** Turning it off takes back everything: the setting, the rows and the files. Returns how many pictures went. */
    public function withdraw(User $user): int
    {
        $user->forceFill(['train_consent_at' => null])->save();

        return $this->forget((int) $user->id);
    }

    /** Deletes every training picture of this person (also used when the account is deleted). */
    public function forget(int $userId): int
    {
        $paths = DB::table('nano_libo_samples')->where('user_id', $userId)->pluck('path')->all();
        Storage::disk('local')->delete($paths);

        return DB::table('nano_libo_samples')->where('user_id', $userId)->delete();
    }

    /**
     * Keeps the pictures of one finished drawing when everything allows it. Never throws: a
     * training picture must never cost the customer their reply.
     *
     * @param  array<string, mixed>  $job  the drawing job (ImageMaker)
     * @param  array<string, string>  $pictures  file name under generated/ => the provider that drew it
     */
    public function collect(?User $user, array $job, array $pictures, ?int $messageId = null): int
    {
        try {
            if ($user === null || $pictures === [] || $this->whyNot($user, $job) !== null) {
                return 0;
            }
            $caption = $this->caption($user, (string) ($job['o'] ?? $job['p']));
            $allowed = (array) config('chatflex.images.nano_libo.training.providers', []);
            $kept = 0;
            foreach ($pictures as $name => $provider) {
                if (! in_array($provider, $allowed, true) || ! Storage::disk('local')->exists('generated/'.$name)) {
                    continue;
                }
                $bytes = (string) Storage::disk('local')->get('generated/'.$name);
                $hash = hash('sha256', $bytes);
                if (DB::table('nano_libo_samples')->where('sha256', $hash)->exists()) {
                    continue;
                }
                $path = self::FOLDER.Str::lower(Str::random(32)).'.'.pathinfo($name, PATHINFO_EXTENSION);
                Storage::disk('local')->put($path, $bytes);
                DB::table('nano_libo_samples')->insert([
                    'user_id' => $user->id, 'message_id' => $messageId, 'path' => $path, 'sha256' => $hash, 'caption' => $caption,
                    'provider' => $provider, 'status' => 'pending', 'created_at' => now(), 'updated_at' => now(),
                ]);
                $kept++;
            }

            return $kept;
        } catch (Throwable) {
            return 0;
        }
    }

    /**
     * Why this drawing is not kept, or null when it may be.
     *
     * @param  array<string, mixed>  $job
     */
    public function whyNot(User $user, array $job): ?string
    {
        $prompt = (string) ($job['p'] ?? '');

        return match (true) {
            $user->train_consent_at === null => 'no_consent',
            $user->suspended_at !== null => 'suspended',
            $this->likelyMinor((int) $user->id) => 'minor',
            // Made from a photo the customer sent, or from an earlier picture of theirs: personal, maybe a real face.
            isset($job['src']) || isset($job['act']) => 'personal_photo',
            isset($job['file']) || isset($job['ad']) => 'not_a_picture',
            preg_match(self::REAL_PERSON, $prompt.' '.($job['o'] ?? '')) === 1 => 'real_person',
            ContentSafety::local($prompt, 'image') !== null => 'unsafe',
            default => null,
        };
    }

    public function likelyMinor(int $userId): bool
    {
        foreach (['study_notes', 'study_quizzes'] as $table) {
            if (DB::table($table)->where('user_id', $userId)->whereIn('grade', self::SCHOOL_GRADES)->exists()) {
                return true;
            }
        }

        return false;
    }

    /** The English description the picture was drawn from, without names, phones, emails or links. */
    public function caption(User $user, string $prompt): string
    {
        $scrubbed = (new PiiScrubber([(string) $user->name]))->scrub($prompt);
        // A training caption carries no placeholders: the masked detail is simply left out.
        $scrubbed = str_replace([PiiScrubber::NAME, PiiScrubber::PHONE, PiiScrubber::EMAIL, PiiScrubber::LINK, PiiScrubber::NUMBER, PiiScrubber::ADDRESS], '', $scrubbed);

        return mb_substr(trim((string) preg_replace('/\s{2,}/u', ' ', $scrubbed), " ,.\t\n"), 0, 1000);
    }

    /**
     * Rejects (and deletes the file of) every kept picture that may no longer be used: its reply got
     * a 👎 or was reported, its owner took the agreement back, was suspended, or now looks under 18.
     * Run before every review list and every export. Returns how many were rejected.
     */
    public function sweep(): int
    {
        $rejected = 0;
        $open = fn () => DB::table('nano_libo_samples')->where('nano_libo_samples.status', '!=', 'rejected');
        $reasons = [
            'disliked' => $open()->whereIn('message_id', DB::table('message_feedback')->where('rating', '<', 0)->select('message_id')),
            'reported' => $open()->whereIn('message_id', DB::table('content_reports')->whereNotNull('message_id')->where('status', '!=', 'dismissed')->select('message_id')),
            'no_consent' => $open()->whereIn('user_id', DB::table('users')->whereNull('train_consent_at')->select('id')),
            'suspended' => $open()->whereIn('user_id', DB::table('users')->whereNotNull('suspended_at')->select('id')),
            'unsafe' => $open()->whereIn('user_id', DB::table('safety_events')->whereNotNull('user_id')->where('category', 'sexual_minors')->select('user_id')),
            'minor' => $open()->where(fn ($query) => $query
                ->whereIn('user_id', DB::table('study_notes')->whereIn('grade', self::SCHOOL_GRADES)->select('user_id'))
                ->orWhereIn('user_id', DB::table('study_quizzes')->whereIn('grade', self::SCHOOL_GRADES)->select('user_id'))),
        ];
        foreach ($reasons as $reason => $query) {
            foreach ($query->get(['nano_libo_samples.id', 'nano_libo_samples.path']) as $sample) {
                $this->reject((int) $sample->id, $reason);
                $rejected++;
            }
        }

        return $rejected;
    }

    /** A rejected picture keeps only its row (so the same file is not collected again); the file goes. */
    public function reject(int $id, string $reason): bool
    {
        $path = DB::table('nano_libo_samples')->where('id', $id)->value('path');
        if (! is_string($path)) {
            return false;
        }
        Storage::disk('local')->delete($path);

        return DB::table('nano_libo_samples')->where('id', $id)->update([
            'status' => 'rejected', 'reject_reason' => mb_substr($reason, 0, 30), 'reviewed_at' => now(), 'updated_at' => now(),
        ]) === 1;
    }

    public function approve(int $id): bool
    {
        return DB::table('nano_libo_samples')->where('id', $id)->where('status', 'pending')
            ->update(['status' => 'approved', 'reviewed_at' => now(), 'updated_at' => now()]) === 1;
    }
}
