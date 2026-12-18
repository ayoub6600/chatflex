<?php

namespace App\Domains\Release;

use App\Domains\Identity\AccountMail;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Mail;

/**
 * Google Play closed testing from the owner's chat.
 *
 * Play needs 12 testers opted in for 14 days before an app can go to
 * production. The owner writes «ضيف مختبر someone@gmail.com» (or several
 * addresses at once) and ChatFlex keeps the list, emails each tester their
 * invite when mail is set up, and hands the owner a ready message to send on
 * WhatsApp. «المختبرين» shows the list and how far the 14 days have gone.
 *
 * The Play Developer API can only attach Google Groups to a testing track,
 * not single addresses, so testers join through the group's link once and
 * then accept the Play invite; both links are in the message they get.
 */
final class PlayTesters
{
    public const NEEDED = 12;

    public const DAYS = 14;

    private const WORDS = '/(مختبر|مختبرين|المختبرين|تستر|تيستر|التستر|التسترز|tester|testers)/iu';

    /** @return array{source: string, emails: list<string>}|null */
    public static function command(string $message): ?array
    {
        if (preg_match(self::WORDS, $message) !== 1) {
            return null;
        }
        preg_match_all('/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/', $message, $found);
        $emails = [];
        foreach ($found[0] as $email) {
            $email = mb_strtolower(trim($email, '.'));
            if (filter_var($email, FILTER_VALIDATE_EMAIL)) {
                $emails[] = $email;
            }
        }
        $emails = array_values(array_unique($emails));
        // Without an address, only a short ask for the list counts («وين وصلو المختبرين؟»).
        if ($emails === [] && (mb_strlen(trim($message)) > 40 || preg_match('/(المختبرين|التسترز|testers)/iu', $message) !== 1)) {
            return null;
        }

        return ['source' => 'testers', 'emails' => array_slice($emails, 0, 50)];
    }

    /** Adds the addresses and answers the owner with where testing stands. */
    public function handle(int $ownerId, array $emails): string
    {
        $added = [];
        $mailed = 0;
        foreach ($emails as $email) {
            $exists = DB::table('play_testers')->where('email', $email)->exists();
            if ($exists) {
                continue;
            }
            DB::table('play_testers')->insert(['email' => $email, 'added_by' => $ownerId, 'created_at' => now(), 'updated_at' => now()]);
            $added[] = $email;
            if ($this->mail($email)) {
                DB::table('play_testers')->where('email', $email)->update(['invited_at' => now()]);
                $mailed++;
            }
        }

        $total = DB::table('play_testers')->count();
        $lines = [];
        if ($emails !== []) {
            $already = count($emails) - count($added);
            $lines[] = $added === [] ? 'هذوم مضافين من قبل ✅' : 'تمام، ضفت '.count($added).' مختبر ✅'.($already > 0 ? " ({$already} كانو مضافين من قبل)" : '');
            if ($added !== [] && $mailed === count($added)) {
                $lines[] = 'وبعتتلهم الدعوة على الإيميل.';
            } elseif ($added !== []) {
                $lines[] = 'ابعتلهم الرسالة هذي على واتساب باش يدخلو:';
                $lines[] = '';
                $lines[] = $this->invitation();
            }
            $lines[] = '';
        }
        $lines[] = $this->progress($total);
        if ($emails === [] && $total > 0) {
            $lines[] = '';
            foreach (DB::table('play_testers')->orderBy('id')->limit(50)->pluck('email') as $i => $email) {
                $lines[] = ($i + 1).'. '.$email;
            }
        }
        if (! $this->ready()) {
            $lines[] = '';
            $lines[] = '⚠️ رابط مجموعة المختبرين مش مضبوط في السيرفر بعد (CHATFLEX_PLAY_TESTERS_GROUP_URL)، الدعوة توصل بس الانضمام يستنى الرابط.';
        }

        return implode("\n", $lines);
    }

    /** The message a tester gets: join the group, then accept the test and install. */
    public function invitation(): string
    {
        $config = config('chatflex.play_testing');

        return "أهلا 👋 انضم معانا كمختبر لتطبيق شات فلكس على جوجل بلاي:\n"
            .'1) ادخل بنفس الجيميل هذا وانضم للمجموعة: '.($config['group_url'] ?: '…')."\n"
            .'2) اضغط «أصبح مختبرًا» هنا: '.$config['opt_in_url']."\n"
            .'3) نزّل التطبيق من جوجل بلاي: '.$config['store_url']."\n"
            .'وخليه على تليفونك 14 يوم وجربه من وقت لوقت. شكرًا 🙏';
    }

    private function progress(int $total): string
    {
        $first = DB::table('play_testers')->min('created_at');
        $days = $first === null ? 0 : (int) floor(now()->diffInDays($first, absolute: true));
        $left = max(0, self::NEEDED - $total);
        $text = "المختبرين: {$total} من ".self::NEEDED.($left > 0 ? " (ناقصين {$left})" : ' ✅');
        if ($total >= self::NEEDED) {
            $text .= "\nمرت {$days} يوم من ".self::DAYS.($days >= self::DAYS ? '، تقدر تطلب النشر الرسمي من جوجل بلاي كونسول ✅' : '');
        }

        return $text;
    }

    private function ready(): bool
    {
        return (string) config('chatflex.play_testing.group_url') !== '';
    }

    private function mail(string $email): bool
    {
        if (! $this->ready() || ! AccountMail::available()) {
            return false;
        }
        try {
            Mail::raw($this->invitation(), fn ($message) => $message->to($email)->subject('دعوة لتجربة شات فلكس على جوجل بلاي'));

            return true;
        } catch (\Throwable $e) {
            report($e);

            return false;
        }
    }
}
