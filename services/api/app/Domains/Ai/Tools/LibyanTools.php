<?php

namespace App\Domains\Ai\Tools;

use App\Domains\Billing\ExchangeRate;
use App\Domains\Market\MarketPrices;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * The "Libyan tools" extension: when a message asks about the dollar in the market,
 * prayer times or the weather, fresh facts are fetched and handed to the assistant, so it
 * answers with today's numbers instead of guessing. No key is needed: the dollar comes from
 * our own rate feed, prayer times from AlAdhan (Egyptian authority method, used in Libya)
 * and the weather from Open-Meteo. Each fact is cached for a while.
 */
final class LibyanTools
{
    /** City name as people write it => [English name, latitude, longitude]. */
    public const CITIES = [
        'طرابلس' => ['Tripoli', 32.8872, 13.1913], 'بنغازي' => ['Benghazi', 32.1167, 20.0667],
        'مصراتة' => ['Misrata', 32.3754, 15.0925], 'مصراته' => ['Misrata', 32.3754, 15.0925],
        'الزاوية' => ['Zawiya', 32.7571, 12.7276], 'الزاويه' => ['Zawiya', 32.7571, 12.7276],
        'سبها' => ['Sabha', 27.0377, 14.4283], 'البيضاء' => ['Bayda', 32.7627, 21.7551],
        'طبرق' => ['Tobruk', 32.0836, 23.9764], 'زليتن' => ['Zliten', 32.4674, 14.5687],
        'الخمس' => ['Khoms', 32.6486, 14.2619], 'سرت' => ['Sirte', 31.2089, 16.5887],
        'غريان' => ['Gharyan', 32.1722, 13.0203], 'درنة' => ['Derna', 32.767, 22.6367],
        'درنه' => ['Derna', 32.767, 22.6367], 'اجدابيا' => ['Ajdabiya', 30.7554, 20.2263],
        'زوارة' => ['Zuwara', 32.9312, 12.082], 'زواره' => ['Zuwara', 32.9312, 12.082],
        'ترهونة' => ['Tarhuna', 32.435, 13.6332], 'صبراتة' => ['Sabratha', 32.7933, 12.4885],
        'بني وليد' => ['Bani Walid', 31.7566, 13.9942], 'الكفرة' => ['Kufra', 24.1997, 23.2905],
        'غات' => ['Ghat', 24.9647, 10.1728], 'يفرن' => ['Yafran', 32.0629, 12.5286],
        'نالوت' => ['Nalut', 31.868, 10.9812], 'المرج' => ['Marj', 32.4925, 20.8308],
        'جنزور' => ['Janzour', 32.8167, 13.0167], 'تاجوراء' => ['Tajura', 32.8817, 13.3506],
        'هون' => ['Hun', 29.1268, 15.9477],
    ];

    private const DOLLAR = '/(دولار|الدولار|يورو|اليورو|سعر الصرف|العمل[هة] الصعب[هة]|السوق الموازي|\bdollar\b|\busd\b|\beur\b)/iu';

    private const PRAYER = '/(صلا[ةه]|الصلا[ةه]|اذان|أذان|الآذان|الفجر|الظهر|العصر|المغرب|العشاء|امساك|إمساك|prayer)/iu';

    private const WEATHER = '/(طقس|الطقس|الجو |الجو$|جو اليوم|الحرار[ةه]|درج[ةه] الحرار[ةه]|مطر|أمطار|امطار|رياح|غبر[ةه]|قبلي|weather)/iu';

    private const GOLD = '/(ذهب|الذهب|عيار|\bgold\b)/iu';

    private const FUEL = '/(بنزين|البنزين|نافط[ةه]|النافط[ةه]|ديزل|الديزل|محروقات|المحروقات|وقود|الوقود|\bfuel\b|\bpetrol\b|\bdiesel\b)/iu';

    public function __construct(private readonly ExchangeRate $rates, private readonly MarketPrices $market) {}

    /**
     * Facts for this message, as lines for the assistant, or null when it asks for none of them.
     */
    public function facts(string $message): ?string
    {
        if (! config('chatflex.tools.enabled', true)) {
            return null;
        }
        $message = mb_substr($message, 0, 2000);
        $city = self::city($message);
        $lines = [];
        if (preg_match(self::DOLLAR, $message)) {
            $lines[] = $this->dollar();
        }
        if (preg_match(self::GOLD, $message)) {
            $lines[] = $this->gold();
        }
        if (preg_match(self::FUEL, $message)) {
            $lines[] = $this->fuel();
        }
        if (preg_match(self::PRAYER, $message)) {
            $lines[] = $this->prayers($city);
        }
        if (preg_match(self::WEATHER, $message)) {
            $lines[] = $this->weather($city);
        }
        $lines = array_values(array_filter($lines));

        return $lines === [] ? null : implode("\n", $lines);
    }

    public static function instruction(string $facts): string
    {
        return "\n\nمعلومات حديثة من أدوات شات فلكس الليبية (استعملها كما هي في جوابك، وقول إنها تقريبية لو تتغير):\n".$facts;
    }

    /** @return array{0: string, 1: string, 2: float, 3: float} Arabic name, English name, latitude, longitude */
    public static function city(string $message): array
    {
        foreach (self::CITIES as $arabic => [$english, $lat, $lon]) {
            if (mb_strpos($message, trim($arabic)) !== false) {
                return [trim($arabic), $english, $lat, $lon];
            }
        }

        return ['طرابلس', 'Tripoli', 32.8872, 13.1913];
    }

    private function dollar(): ?string
    {
        $rate = $this->rates->current();
        if ($rate === null) {
            return null;
        }
        $when = $rate['posted_at'] ?? $rate['updated_at'];

        return 'سعر الدولار في السوق الموازي الليبي: '.$rate['market'].' دينار للدولار (آخر تحديث '
            .now()->parse($when)->timezone('Africa/Tripoli')->format('Y-m-d H:i').' بتوقيت ليبيا). السعر الرسمي في المصرف المركزي يختلف.';
    }

    private function gold(): ?string
    {
        $values = $this->market->values();
        $parts = [];
        foreach (MarketPrices::KARATS as $item => $karat) {
            if ($values[$item] !== null) {
                $parts[] = "عيار {$karat}: ".ExchangeRate::format($values[$item]).' دينار';
            }
        }

        return $parts === [] ? null : 'سعر جرام الذهب في ليبيا تقريبًا (محسوب من السعر العالمي وسعر الدولار في السوق الموازي، والمصنعية زايدة): '.implode('، ', $parts).'.';
    }

    private function fuel(): ?string
    {
        $parts = array_map(fn ($row) => $row['name_ar'].' '.ExchangeRate::format((int) $row['price_milli']).' دينار لكل '.$row['unit_ar'], MarketPrices::fuel());

        return $parts === [] ? null : 'أسعار المحروقات الرسمية في ليبيا (شركة البريقة، سعر الدولة في المحطات): '.implode('، ', $parts).'.';
    }

    /** @param array{0: string, 1: string, 2: float, 3: float} $city */
    private function prayers(array $city): ?string
    {
        $date = now('Africa/Tripoli')->format('d-m-Y');
        $times = Cache::remember('tools:prayer:'.$city[1].':'.$date, now()->addHours(6), function () use ($city, $date) {
            try {
                $response = Http::acceptJson()->connectTimeout(4)->timeout(8)
                    ->get('https://api.aladhan.com/v1/timings/'.$date, ['latitude' => $city[2], 'longitude' => $city[3], 'method' => 5, 'timezonestring' => 'Africa/Tripoli']);
            } catch (Throwable) {
                return null;
            }
            $t = $response->successful() ? $response->json('data.timings') : null;

            return is_array($t) ? array_intersect_key($t, array_flip(['Fajr', 'Sunrise', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'])) : null;
        });
        if (! is_array($times) || count($times) < 6) {
            Cache::forget('tools:prayer:'.$city[1].':'.$date);

            return null;
        }

        return 'مواقيت الصلاة اليوم في '.$city[0].': الفجر '.$times['Fajr'].'، الشروق '.$times['Sunrise'].'، الظهر '.$times['Dhuhr']
            .'، العصر '.$times['Asr'].'، المغرب '.$times['Maghrib'].'، العشاء '.$times['Isha'].' (بتوقيت ليبيا).';
    }

    /** @param array{0: string, 1: string, 2: float, 3: float} $city */
    private function weather(array $city): ?string
    {
        $key = 'tools:weather:'.$city[1].':'.now('UTC')->format('Y-m-d-H');
        $data = Cache::remember($key, now()->addMinutes(40), function () use ($city) {
            try {
                $response = Http::acceptJson()->connectTimeout(4)->timeout(8)->get('https://api.open-meteo.com/v1/forecast', [
                    'latitude' => $city[2], 'longitude' => $city[3], 'timezone' => 'Africa/Tripoli', 'forecast_days' => 2,
                    'current' => 'temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code',
                    'daily' => 'temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code',
                ]);
            } catch (Throwable) {
                return null;
            }

            return $response->successful() ? $response->json() : null;
        });
        if (! is_array($data) || ! isset($data['current']['temperature_2m'], $data['daily']['temperature_2m_max'][0])) {
            Cache::forget($key);

            return null;
        }
        $now = $data['current'];
        $daily = $data['daily'];
        $tomorrow = isset($daily['temperature_2m_max'][1])
            ? ' بكرة: '.self::sky((int) ($daily['weather_code'][1] ?? 0)).'، من '.round($daily['temperature_2m_min'][1]).' لـ '.round($daily['temperature_2m_max'][1]).'°، احتمال المطر '.(int) ($daily['precipitation_probability_max'][1] ?? 0).'%.'
            : '';

        return 'الطقس في '.$city[0].' توا: '.self::sky((int) ($now['weather_code'] ?? 0)).'، '.round($now['temperature_2m']).'°، رطوبة '
            .(int) ($now['relative_humidity_2m'] ?? 0).'%، رياح '.round($now['wind_speed_10m'] ?? 0).' كم/س. اليوم من '
            .round($daily['temperature_2m_min'][0]).' لـ '.round($daily['temperature_2m_max'][0]).'°، احتمال المطر '
            .(int) ($daily['precipitation_probability_max'][0] ?? 0).'%.'.$tomorrow;
    }

    /** WMO weather code in a few Arabic words. */
    public static function sky(int $code): string
    {
        return match (true) {
            $code === 0 => 'صافي',
            $code <= 2 => 'غيم خفيف',
            $code === 3 => 'مغيّم',
            $code <= 48 => 'ضباب',
            $code <= 67 => 'مطر',
            $code <= 77 => 'ثلج',
            $code <= 82 => 'زخات مطر',
            default => 'عواصف رعدية',
        };
    }
}
