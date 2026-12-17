<?php

namespace App\Domains\Billing;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Mpdf\Mpdf;
use PhpOffice\PhpSpreadsheet\Cell\DataType;
use PhpOffice\PhpSpreadsheet\Spreadsheet;
use PhpOffice\PhpSpreadsheet\Writer\Xlsx;

/**
 * «اصنع لي 10 كروت»: subscription cards the owner makes from the chat.
 *
 * The owner asks in words; the reply carries a [[CARDS:…]] note and the app shows
 * the choices (which plan, how many, which form). Each card is a real recharge card
 * (recharge_cards, redeemed at /billing/redeem): its number is shown once, in the file
 * or the gift picture, and kept only as a keyed hash.
 */
final class GiftCards
{
    public const FORMATS = ['pdf', 'xlsx', 'gift', 'image'];

    public const MAX_COUNT = 200;

    /** Words of an owner asking for cards («اصنع لي كروت», «نبي 10 كروت 25», «دير كرت هدية»). */
    private const ASK = '/(?:كرت|كروت|كارت|كارتات|بطاق[ةه]|بطاقات)\s*(?:اشتراك|شحن|هدي[ةه]|هدايا|\d|[٠-٩]|ب|متاع|فئ[ةه]|$)|(?:اصنع|صنع|دير|ديرلي|اعمل|اعملي|اعمللي|طلع|طلعلي|ولّد|ولد|جهز|جهزلي|نبي|نبيك|ابي)\s*(?:لي\s*)?(?:\d+|[٠-٩]+)?\s*(?:كرت|كروت|كارت|بطاق)/u';

    private const MARKER = '[[CARDS]]';

    public function __construct(private readonly Wallet $wallet) {}

    /** Told to the model in the owner's chats only. */
    public static function instruction(): string
    {
        return "\nكروت الاشتراك (للمالك بس): لو طلب كروت اشتراك أو شحن أو كرت هدية، ما تكتبش أرقام كروت من عندك أبدا. "
            ."قوله جملة قصيرة إنك جهزتله الخيارات يختار منها، وفي آخر ردك سطر وحده:\n"
            ."[[CARDS]] العدد لو قاله | الفئة بالدينار لو قالها | الشكل لو قاله (pdf ولا excel ولا صورة ولا هدية)\n"
            ."واللي ما قالهش خليه فاضي، التطبيق يسأله عليه بأزرار.\n";
    }

    /** Whether the owner's message asks for cards. */
    public static function asks(string $message): bool
    {
        return preg_match(self::ASK, $message) === 1;
    }

    /**
     * Takes the [[CARDS]] line out of a reply and puts the note the app turns into choices.
     * When the model forgot the line but the owner plainly asked for cards, the note is added anyway.
     */
    public static function extract(string $reply, string $asked): string
    {
        $found = null;
        $kept = [];
        foreach (preg_split('/\R/u', $reply) ?: [] as $line) {
            if (str_starts_with(ltrim($line), self::MARKER)) {
                $found ??= self::prefill(trim(substr(ltrim($line), strlen(self::MARKER))), $asked);

                continue;
            }
            $kept[] = $line;
        }
        // A card number the model wrote itself would not work: never shown.
        $text = trim((string) preg_replace('/\b\d{4}[\s\-]?\d{4}[\s\-]?\d{4}[\s\-]?\d{4}\b/u', '••••', implode("\n", $kept)));
        if ($found === null && self::asks($asked)) {
            $found = self::prefill('', $asked);
        }
        if ($found === null) {
            return $text;
        }

        return ($text === '' ? 'تمام، اختار 👇' : $text)."\n\n".self::note($found);
    }

    /** @param array{n?: int, lyd?: int, f?: string} $prefill */
    public static function note(array $prefill): string
    {
        return '[[CARDS:'.rtrim(strtr(base64_encode((string) json_encode($prefill ?: ['v' => 1])), '+/', '-_'), '=').']]';
    }

    /**
     * What the owner already said: how many, which price, which form.
     *
     * @return array{n?: int, lyd?: int, f?: string}
     */
    public static function prefill(string $line, string $asked): array
    {
        $parts = array_map('trim', explode('|', self::digits($line)));
        $asked = self::digits($asked);
        $prefill = [];
        $count = (int) ($parts[0] ?? 0);
        if ($count < 1 && preg_match('/(\d{1,3})\s*(?:كرت|كروت|كارت|بطاق)/u', $asked, $m) === 1) {
            $count = (int) $m[1];
        }
        if ($count < 1 && preg_match('/(?:كرت|كارت|بطاق[ةه])\s*(?:واحد|وحد[ةه]|هدي[ةه])/u', $asked) === 1) {
            $count = 1;
        }
        if ($count >= 1) {
            $prefill['n'] = min($count, self::MAX_COUNT);
        }
        $lyd = (int) ($parts[1] ?? 0);
        if ($lyd < 1 && preg_match('/(\d{2,3})\s*(?:دينار|د\.?\s*ل|ليبي)|(?:متاع|فئ[ةه]|ب)\s*(\d{2,3})\b/u', $asked, $m) === 1) {
            $lyd = (int) ($m[1] !== '' ? $m[1] : ($m[2] ?? 0));
        }
        if ($lyd >= 1) {
            $prefill['lyd'] = $lyd;
        }
        $form = mb_strtolower(($parts[2] ?? '').' '.$asked);
        $prefill += match (true) {
            preg_match('/صور[ةه]|image|png|واتس/u', $form) === 1 => ['f' => 'image'],
            preg_match('/هدي[ةه]|gift/u', $form) === 1 && preg_match('/pdf|بي دي اف/u', $form) === 1 => ['f' => 'gift'],
            preg_match('/excel|اكسل|إكسل|xlsx/u', $form) === 1 => ['f' => 'xlsx'],
            preg_match('/pdf|بي دي اف|طباع/u', $form) === 1 => ['f' => 'pdf'],
            preg_match('/هدي[ةه]|gift/u', $form) === 1 => ['f' => 'image'],
            default => [],
        };

        return $prefill;
    }

    /**
     * The plans the owner can make cards for, cheapest first, with the dollar price beside the dinar one.
     *
     * @return list<array<string, mixed>>
     */
    public function plans(): array
    {
        return DB::table('plans')->where('active', true)->where('code', '!=', Referrals::BONUS_PLAN)->orderBy('price_minor')->get()
            ->map(fn ($plan) => Wallet::planShape($plan, true) + ['price_lyd' => round((int) $plan->price_minor / Wallet::LYD_MINOR_UNIT, 2)])
            ->values()->all();
    }

    /**
     * Makes real cards for a plan. Must run inside a transaction.
     *
     * @return list<string> card numbers as 0000-0000-0000-0000
     */
    public function issue(int $planId, int $count, string $batch, ?int $ownerId): array
    {
        $codes = [];
        while (count($codes) < $count) {
            $digits = $this->wallet->newCode();
            $inserted = DB::table('recharge_cards')->insertOrIgnore([
                'plan_id' => $planId, 'batch' => $batch, 'code_hash' => $this->wallet->hashCode($digits),
                'code_last4' => substr($digits, -4), 'status' => 'unused', 'created_by' => $ownerId,
                'created_at' => now(), 'updated_at' => now(),
            ]);
            if ($inserted === 1) {
                $codes[] = implode('-', str_split($digits, 4));
            }
        }

        return $codes;
    }

    /**
     * The file for the cards (print sheet, Excel list or one designed gift card); null for «image»,
     * which the app draws itself so the Arabic is shaped right and it goes straight to WhatsApp.
     *
     * @param  list<string>  $codes
     * @return array{name: string, title: string}|null
     */
    public function file(string $format, object $plan, array $codes, string $batch, ?string $to = null): ?array
    {
        $title = 'كروت '.$plan->name_ar.' '.$batch;
        [$kind, $bytes] = match ($format) {
            'pdf' => ['pdf', $this->sheet($plan, $codes)],
            'xlsx' => ['xlsx', $this->excel($plan, $codes, $batch)],
            'gift' => ['pdf', $this->gift($plan, $codes, $to)],
            default => [null, null],
        };
        if ($kind === null) {
            return null;
        }
        if ($format === 'gift') {
            $title = 'هدية ChatFlex - '.$plan->name_ar;
        }
        $name = Str::lower(Str::random(40)).'.'.$kind;
        Storage::disk('local')->put('generated/files/'.$name, $bytes);
        Cache::put('file-title:'.$name, $title, now()->addYear());

        return ['name' => $name, 'title' => $title];
    }

    /** @return array{lyd: string, usd: ?string, days: int, messages: int} */
    public static function facts(object $plan): array
    {
        $lyd = (int) $plan->price_minor / Wallet::LYD_MINOR_UNIT;
        $usd = isset($plan->price_usd_cents) && (int) $plan->price_usd_cents > 0 ? (int) $plan->price_usd_cents / 100 : null;

        return [
            'lyd' => rtrim(rtrim(number_format($lyd, 2, '.', ''), '0'), '.').' د.ل',
            'usd' => $usd === null ? null : '$'.rtrim(rtrim(number_format($usd, 2, '.', ''), '0'), '.'),
            'days' => (int) $plan->period_days, 'messages' => (int) $plan->message_units,
        ];
    }

    /** @param list<string> $codes */
    private function sheet(object $plan, array $codes): string
    {
        $facts = self::facts($plan);
        $cards = '';
        foreach ($codes as $index => $code) {
            $cards .= ($index % 2 === 0 ? '<tr>' : '')
                .'<td class="c"><div class="top"><span class="brand">ChatFlex</span> · <span class="price">'.e($facts['lyd']).'</span></div>'
                .'<div class="plan">'.e($plan->name_ar).' · '.$facts['days'].' يوم · '.$facts['messages'].' رسالة</div>'
                .'<div class="code"><bdo dir="ltr">'.e($code).'</bdo></div>'
                .'<div class="how">افتح تطبيق ChatFlex، ثم المحفظة، ثم «اشحن بكرت» واكتب الرقم</div></td>'
                .($index % 2 === 1 || $index === count($codes) - 1 ? '</tr>' : '');
        }

        return $this->pdf('<style>table{border-collapse:separate;border-spacing:4mm;width:100%}'
            .'td.c{width:50%;height:46mm;border:0.6mm dashed #e8590c;border-radius:4mm;padding:4mm;background:#fff8f2;vertical-align:top}'
            .'.top{font-size:12pt;text-align:center}.brand{color:#e8590c;font-weight:bold}.price{font-weight:bold;font-size:14pt;color:#1f2430}'
            .'.plan{color:#555;font-size:9.5pt;margin-top:2mm;text-align:center}.code{font-family:dejavusansmono;font-size:15pt;font-weight:bold;letter-spacing:1px;margin:4mm 0 3mm;text-align:center;color:#1f2430}'
            .'.how{color:#777;font-size:8pt;text-align:center}</style><table>'.$cards.'</table>', 'A4', 8);
    }

    /** @param list<string> $codes */
    private function gift(object $plan, array $codes, ?string $to): string
    {
        $facts = self::facts($plan);
        $pages = [];
        foreach ($codes as $code) {
            $pages[] = '<div class="card">'
                .'<div class="gift">هدية لك'.($to !== null && $to !== '' ? '، '.e($to) : '').'</div>'
                .'<div class="brand">ChatFlex</div>'
                .'<div class="plan">'.e($plan->name_ar).'</div>'
                .'<div class="facts">'.$facts['days'].' يوم · '.$facts['messages'].' رسالة · '.(int) ($plan->voice_minutes ?? 0).' دقيقة صوت</div>'
                .'<div class="code"><bdo dir="ltr">'.e($code).'</bdo></div>'
                .'<div class="how">حمّل تطبيق ChatFlex، افتح المحفظة، اضغط «اشحن بكرت» واكتب الرقم.<br>مساعدك الذكي باللهجة الليبية</div></div>';
        }

        return $this->pdf('<style>body{background:#16181d}'
            .'.card{border-radius:6mm;background:#1f232b;border:0.8mm solid #e8590c;padding:9mm 8mm;text-align:center;color:#fff;height:110mm}'
            .'.gift{color:#ffb380;font-size:15pt}.brand{color:#e8590c;font-size:30pt;font-weight:bold;margin:4mm 0 2mm}'
            .'.plan{font-size:19pt;font-weight:bold}.facts{color:#c9ccd3;font-size:10.5pt;margin:2mm 0 7mm}'
            .'.code{font-family:dejavusansmono;background:#fff;color:#1f2430;border-radius:3mm;padding:4mm;font-size:17pt;font-weight:bold;letter-spacing:1px}'
            .'.how{color:#c9ccd3;font-size:9.5pt;margin-top:6mm}</style>'.implode('<pagebreak />', $pages), [150, 150], 10);
    }

    /** @param list<string> $codes */
    private function excel(object $plan, array $codes, string $batch): string
    {
        $facts = self::facts($plan);
        $book = new Spreadsheet;
        $sheet = $book->getActiveSheet()->setTitle('كروت')->setRightToLeft(true);
        $sheet->fromArray(['#', 'رقم الكرت', 'الباقة', 'السعر', 'بالدولار', 'المدة (يوم)', 'الرسائل', 'الدفعة'], null, 'A1');
        foreach ($codes as $index => $code) {
            $row = $index + 2;
            $sheet->setCellValue('A'.$row, $index + 1);
            $sheet->setCellValueExplicit('B'.$row, $code, DataType::TYPE_STRING);
            $sheet->fromArray([$plan->name_ar, $facts['lyd'], $facts['usd'] ?? '', $facts['days'], $facts['messages'], $batch], null, 'C'.$row);
        }
        $sheet->getStyle('A1:H1')->getFont()->setBold(true);
        foreach (range('A', 'H') as $column) {
            $sheet->getColumnDimension($column)->setAutoSize(true);
        }
        $out = fopen('php://memory', 'w+');
        (new Xlsx($book))->save($out);
        rewind($out);

        return (string) stream_get_contents($out);
    }

    /** @param string|array{0: int, 1: int} $format */
    private function pdf(string $html, string|array $format, int $margin): string
    {
        $directory = storage_path('app/mpdf');
        if (! is_dir($directory)) {
            mkdir($directory, 0775, true);
        }
        $pdf = new Mpdf(['mode' => 'utf-8', 'format' => $format, 'tempDir' => $directory, 'default_font' => 'dejavusans',
            'margin_top' => $margin, 'margin_bottom' => $margin, 'margin_left' => $margin, 'margin_right' => $margin]);
        $pdf->autoScriptToLang = true;
        $pdf->autoLangToFont = true;
        $pdf->SetDirectionality('rtl');
        $pdf->SetCreator('ChatFlex');
        $pdf->WriteHTML($html);

        return $pdf->Output('', 'S');
    }

    /** Arabic-Indic digits typed by the owner, as ASCII. */
    private static function digits(string $text): string
    {
        return strtr($text, ['٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9']);
    }

    /** The URL a file is served at. */
    public static function url(string $name): string
    {
        return url('/api/v1/files/'.$name);
    }
}
