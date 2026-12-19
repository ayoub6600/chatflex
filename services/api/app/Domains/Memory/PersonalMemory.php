<?php

namespace App\Domains\Memory;

use App\Models\User;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Throwable;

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

    /** «ذاكرة الحياة»: [[REMIND: 2026-12-21 09:00 || what to remind]] or [[REMIND: +2h || …]], optional || yearly. */
    private const REMIND_PATTERN = '/\[\[REMIND:\s*([^\]]{4,400}?)\s*\]\]/u';

    /** Reminders are set and sent in Libya's time. */
    public const TIMEZONE = 'Africa/Tripoli';

    /** At most this many reminders waiting per customer, so a confused model can't flood their phone. */
    public const MAX_REMINDERS = 30;

    public function enabled(User $user): bool
    {
        return (bool) $user->memory_enabled;
    }

    /** @return list<array{id: int, content: string, follow_up: ?string, remind_at: ?string, repeat: ?string, source: string, created_at: string}> */
    public function items(int $userId): array
    {
        return DB::table('user_memories')->where('user_id', $userId)->orderBy('id')->get()
            ->map(fn ($row) => ['id' => (int) $row->id, 'content' => (string) $row->content,
                'follow_up' => $row->asked_at === null && $row->follow_up !== null ? (string) $row->follow_up : null,
                // Libya time, as the customer reads it: "2026-12-21 09:00".
                'remind_at' => $this->waiting($row) ? CarbonImmutable::parse($row->remind_at, 'UTC')->setTimezone(self::TIMEZONE)->format('Y-m-d H:i') : null,
                'repeat' => $row->repeat ?? null,
                'source' => (string) $row->source, 'created_at' => (string) $row->created_at])->all();
    }

    private function waiting(object $row): bool
    {
        return ($row->remind_at ?? null) !== null && ($row->reminded_at ?? null) === null;
    }

    /** Now in Libya, the way the model is told it (it writes reminder times in this clock). */
    public static function libyaNow(): string
    {
        $now = CarbonImmutable::now(self::TIMEZONE);
        $days = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];

        return $days[$now->dayOfWeek].' '.$now->format('Y-m-d H:i');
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
            ."لو طلب تنسى حاجة، زيد [[FORGET: كلمة منها]] وأكدله إنك نسيتها.\n"
            .$this->lifeInstruction();
    }

    /**
     * «ذاكرة الحياة»: the octopus sets reminders by itself for what the customer mentions (an appointment,
     * a birthday, medicine running out) and the phone gets them at that time. Only the date is in here
     * (not the minute), so the instructions stay cacheable through the day.
     */
    public function lifeInstruction(bool $withClock = false): string
    {
        $now = CarbonImmutable::now(self::TIMEZONE);

        return "\nذاكرة الحياة (تذكير من عندك من غير ما يطلب):\n"
            .'اليوم '.($withClock ? self::libyaNow() : $now->format('Y-m-d'))." بتوقيت ليبيا.\n"
            .'لو ذكر موعد ولا مناسبة ولا حاجة لازم يديرها في وقت معيّن (طبيب، امتحان، سفر، عرس، دفع فاتورة، تجديد جواز، دوا يكمل، عيد ميلاد حد يحبه)، '
            .'حطله تذكير بروحك من غير ما تسأله، وقوله في كلمتين «حطيتلك تذكير ⏰». '
            .'الوقت المناسب: قبل الموعد بساعة، ولو اليوم كله (امتحان، عرس) الصبح 09:00 متاع نفس اليوم، ولو يحتاج تجهيز (سفر، دفع) قبلها بيوم. '
            ."اكتب في آخر ردك سطر: [[REMIND: YYYY-MM-DD HH:MM || نص التذكير قصير ودافي بالليبي]]، أو لوقت قريب [[REMIND: +30m || ...]] / [[REMIND: +2h || ...]] / [[REMIND: +3d || ...]]. "
            ."لأعياد الميلاد والمناسبات اللي تتعاود كل سنة زيد في الآخر || yearly. لو طلب يلغي تذكير، استعمل [[FORGET: كلمة منه]].\n";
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
        $reminders = 0;
        if (preg_match_all(self::REMIND_PATTERN, $reply, $matches) > 0 && $enabled) {
            foreach ($matches[1] as $note) {
                [$when, $what, $repeat] = array_pad(array_map('trim', explode('||', (string) $note, 3)), 3, null);
                $reminders += $this->remind($user->id, (string) $when, (string) $what, $repeat, 'chat') !== null ? 1 : 0;
            }
        }
        $text = trim((string) preg_replace([self::ME_PATTERN, self::FORGET_PATTERN, self::REMIND_PATTERN], '', $reply));
        $text = (string) preg_replace("/\n{3,}/u", "\n\n", $text);

        return ['text' => $text === '' ? 'تمام 👍' : $text, 'saved' => $saved, 'forgotten' => $forgotten, 'reminders' => $reminders];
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

    /**
     * Saves a reminder the octopus set: a memory that the phone gets as a notification at [when].
     * The same reminder said twice moves the time instead of adding a second one.
     */
    public function remind(int $userId, string $when, string $what, ?string $repeat = null, string $source = 'chat'): ?int
    {
        $at = self::parseWhen($when);
        $what = $this->oneLine($what, 200);
        if ($at === null || mb_strlen($what) < 3) {
            return null;
        }
        $repeat = $repeat !== null && mb_strtolower(trim($repeat)) === 'yearly' ? 'yearly' : null;
        $key = $this->normalize($what);
        foreach (DB::table('user_memories')->where('user_id', $userId)->get(['id', 'content']) as $row) {
            if ($this->normalize((string) $row->content) === $key) {
                DB::table('user_memories')->where('id', $row->id)->update([
                    'remind_at' => $at->utc(), 'repeat' => $repeat, 'reminded_at' => null, 'updated_at' => now()]);

                return (int) $row->id;
            }
        }
        $waiting = DB::table('user_memories')->where('user_id', $userId)->whereNotNull('remind_at')->whereNull('reminded_at')->count();
        if ($waiting >= self::MAX_REMINDERS) {
            return null;
        }
        $id = $this->add($userId, $what, null, $source);
        if ($id !== null) {
            DB::table('user_memories')->where('id', $id)->update(['remind_at' => $at->utc(), 'repeat' => $repeat]);
        }

        return $id;
    }

    /**
     * "2026-12-21 09:00" or "2026-12-21" (09:00) in Libya time, or "+30m", "+2h", "+3d" from now.
     * Only the future, up to about a year ahead (a yearly reminder this year's date already passed
     * moves to next year).
     */
    public static function parseWhen(string $when): ?CarbonImmutable
    {
        $when = trim(strtr($when, ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9']));
        $now = CarbonImmutable::now(self::TIMEZONE);
        try {
            if (preg_match('/^\+\s*(\d{1,4})\s*([mhd])$/i', $when, $m) === 1) {
                $n = (int) $m[1];
                $at = match (strtolower($m[2])) {
                    'm' => $now->addMinutes($n), 'h' => $now->addHours($n), default => $now->addDays($n),
                };
            } elseif (preg_match('/^(\d{4}-\d{1,2}-\d{1,2})(?:[ T](\d{1,2}):(\d{2}))?$/', $when, $m) === 1) {
                $at = CarbonImmutable::createFromFormat('Y-n-j G:i', preg_replace('/-0?/', '-', $m[1]).' '.(isset($m[2]) ? ((int) $m[2]).':'.$m[3] : '9:00'), self::TIMEZONE);
                if ($at === false) {
                    return null;
                }
            } else {
                return null;
            }
        } catch (Throwable) {
            return null;
        }
        if ($at->lessThan($now->addMinutes(1)) || $at->greaterThan($now->addDays(400))) {
            return null;
        }

        return $at;
    }

    /**
     * Reminders due now, each claimed once (a yearly one moves to next year). Old ones the server
     * missed by more than a day are dropped quietly: a late «موعدك بعد ساعة» is worse than none.
     *
     * @return list<array{id: int, user_id: int, text: string}>
     */
    public function claimDue(int $limit = 500): array
    {
        $due = DB::table('user_memories')->join('users', 'users.id', '=', 'user_memories.user_id')
            ->where('users.memory_enabled', true)->whereNull('user_memories.reminded_at')
            ->where('user_memories.remind_at', '<=', now())->orderBy('user_memories.remind_at')->limit($limit)
            ->get(['user_memories.id', 'user_memories.user_id', 'user_memories.content', 'user_memories.remind_at', 'user_memories.repeat']);
        $claimed = [];
        foreach ($due as $row) {
            $at = CarbonImmutable::parse($row->remind_at, 'UTC');
            $changes = $row->repeat === 'yearly'
                ? ['remind_at' => $at->addYear(), 'updated_at' => now()]
                : ['reminded_at' => now(), 'updated_at' => now()];
            $won = DB::table('user_memories')->where('id', $row->id)->whereNull('reminded_at')
                ->where('remind_at', $row->remind_at)->update($changes) === 1;
            if ($won && $at->greaterThan(now()->subDay())) {
                $claimed[] = ['id' => (int) $row->id, 'user_id' => (int) $row->user_id, 'text' => (string) $row->content];
            }
        }

        return $claimed;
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
