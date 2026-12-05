<?php

namespace App\Services\SupportAssistant;

use App\Models\Setting;

/**
 * The `support_assistant` Setting (one JSON value, edited from Admin). OFF by default and, in this phase, only for an
 * allowlist of customer ids: the Google project is on the free tier, so it is never on for every customer.
 */
class AssistantSettings
{
    public const KEY = 'support_assistant';

    public const VOICES = ['Achird', 'Puck', 'Orus', 'Charon', 'Fenrir', 'Iapetus', 'Umbriel', 'Algieba', 'Zubenelgenubi', 'Sadachbia',
        'Sulafat', 'Laomedeia', 'Achernar', 'Vindemiatrix', 'Leda', 'Aoede', 'Despina', 'Callirrhoe', 'Autonoe', 'Zephyr', 'Kore'];

    public const DEFAULT_TEAM = [
        ['id' => 'a1', 'name' => 'علي', 'gender' => 'm', 'voice' => 'Achird', 'style' => 'ودود', 'upsell' => false, 'on' => true, 'photo_url' => null],
        ['id' => 'a2', 'name' => 'محمد', 'gender' => 'm', 'voice' => 'Puck', 'style' => 'حيوي', 'upsell' => false, 'on' => true, 'photo_url' => null],
        ['id' => 'a3', 'name' => 'يوسف', 'gender' => 'm', 'voice' => 'Orus', 'style' => 'هادي', 'upsell' => false, 'on' => true, 'photo_url' => null],
        ['id' => 'a4', 'name' => 'سارة', 'gender' => 'f', 'voice' => 'Sulafat', 'style' => 'دافية', 'upsell' => false, 'on' => true, 'photo_url' => null],
        ['id' => 'a5', 'name' => 'ريم', 'gender' => 'f', 'voice' => 'Laomedeia', 'style' => 'لطيفة وتضحك', 'upsell' => true, 'on' => true, 'photo_url' => null],
    ];

    /**
     * «بداية الكلام» (editable from Admin): the first sentence of a customer conversation (call or chat), and the greeting of a
     * call the team places. {name} = the person's first name («حبيبنا» when unknown), {agent} = the team member's name. A placed
     * call always continues with the recording notice and its one question (added by the server, not editable).
     */
    public const DEFAULT_OPENING = 'السلام عليكم يا {name}، معاك {agent} من فريق أطلب، كيف حالك؟ شن الجو؟ الأمور تمام؟';

    public const DEFAULT_CALL_OPENING = 'السلام عليكم يا {name}، معاك {agent} من فريق أطلب، كيف حالك؟';

    /** «وضع الكفيف»: the warmer first sentence for a blind customer (Admin edits it next to opening_line). */
    public const DEFAULT_BLIND_OPENING = 'أهلين يا {name}، يا مرحبا بيك، معاك {agent} من أطلب، والله فرحتنا بمكالمتك… كيف حالك اليوم؟';

    public const OPENING_MAX = 300;

    /** v3: the default ringtone of a team call (AssistantRingtones; ring1 = the built-in one the apps bundle) */
    public const RINGTONE_ID = '/^ring\d{1,6}$/';

    /** «وضع الكفيف»: Admin's intro offer for blind customers (BlindMode), OFF by default. */
    public const BLIND_OFFER = ['enabled' => false, 'kind' => 'free_delivery', 'value' => 0, 'first_orders' => 3, 'ends_at' => null, 'text' => ''];

    public const BLIND_OFFER_KINDS = ['free_delivery', 'delivery_percent'];

    public static function defaults(): array
    {
        return [
            'enabled' => false,
            'allow_user_ids' => [],
            'live_model' => 'gemini-3.8-live',
            'text_model' => 'gemini-flash-lite-latest',
            'call_max_seconds' => 300,
            'per_user_daily_sessions' => 30,
            'global_daily_sessions' => 300,
            // calls the team places (partners, stay feedback): only to allowlisted accounts until the key is a PAID one
            // (Google may use free-tier content to improve its products; it does not on a paid project)
            'paid_key' => false,
            'recording_days' => 90,
            // the owner's rules from «علّم الفريق»: [{id, kind: avoid|say|know, text, at}], read by every prompt
            'style_rules' => [],
            'opening_line' => self::DEFAULT_OPENING,
            'call_opening_line' => self::DEFAULT_CALL_OPENING,
            'blind_opening_line' => self::DEFAULT_BLIND_OPENING,
            'blind_offer' => self::BLIND_OFFER,
            // «حوّلني لريم»: how often the colleague asked for is «مشغول» (never twice in a row for one customer a day)
            'transfer_busy_percent' => 20,
            // the owner's facts the team reads through app_help (voice teach call, «علّم الفريق»): [{id, topic, text, at, by}]
            'knowledge_notes' => [],
            // the dollar office for app_help «usd» (the customer app has no address or phone of its own)
            'usd_office_text' => '',
            'usd_phone' => '',
            'team' => self::DEFAULT_TEAM,
            // v3: the id of the ringtone the apps play for a team call (AssistantRingtones: ring1 built in, others uploaded in Admin)
            'ringtone' => 'ring1',
        ];
    }

    /** The saved value over the defaults (a missing or broken key falls back to its default). */
    public function get(): array
    {
        $saved = Setting::where('key', self::KEY)->value('value');
        $saved = is_array($saved) ? $saved : [];
        $out = self::defaults();
        foreach ($out as $k => $default) {
            if (! array_key_exists($k, $saved)) {
                continue;
            }
            $v = $saved[$k];
            $out[$k] = match (true) {
                is_bool($default) => (bool) $v,
                is_int($default) => is_numeric($v) ? (int) $v : $default,
                is_string($default) => is_string($v) && $v !== '' ? $v : $default,
                default => is_array($v) && ($k !== 'team' || $v !== []) ? $v : $default,
            };
        }
        $out['blind_offer'] = self::normaliseBlindOffer($out['blind_offer'])[0];
        $out['ringtone'] = preg_match(self::RINGTONE_ID, (string) $out['ringtone']) ? (string) $out['ringtone'] : 'ring1';
        $out['allow_user_ids'] = array_values(array_unique(array_map('intval', array_filter((array) $out['allow_user_ids'], 'is_numeric'))));
        $out['team'] = array_map(fn ($a) => is_array($a) ? $a + ['photo_url' => null] : $a, $out['team']);
        foreach ($out['team'] as &$a) {
            if (is_array($a) && empty($a['photo_url'])) {
                $a['photo_url'] = self::defaultPhoto((string) ($a['id'] ?? ''));
            }
        }
        unset($a);

        return $out;
    }

    /** The owner's default picture for a1…a5 (public/assistant-team); an uploaded photo replaces it. */
    public static function defaultPhoto(string $agentId): ?string
    {
        return preg_match('/^a[1-5]$/', $agentId) && is_file(public_path("assistant-team/$agentId.png")) ? asset("assistant-team/$agentId.png") : null;
    }

    public function keyConfigured(): bool
    {
        return trim((string) config('support_assistant.key', '')) !== '';
    }

    /** On for this customer: the switch, the allowlist and a key on the server. */
    public function enabledFor(?int $userId): bool
    {
        $s = $this->get();

        return $s['enabled'] && $userId !== null && in_array($userId, $s['allow_user_ids'], true) && $this->keyConfigured();
    }

    /**
     * The team may call this account: the switch and a key, and either the key is a paid one or the account is on the
     * allowlist (the owner's own test accounts while the project is on the free tier).
     */
    public function mayCall(?int $userId): bool
    {
        $s = $this->get();

        return $s['enabled'] && $userId !== null && $this->keyConfigured() && ($s['paid_key'] || in_array($userId, $s['allow_user_ids'], true));
    }

    /** @return array|null the agent (only if switched on) */
    public function agent(string $id): ?array
    {
        foreach ($this->get()['team'] as $a) {
            if (($a['id'] ?? null) === $id && ! empty($a['on'])) {
                return $a;
            }
        }

        return null;
    }

    /**
     * Validates an Admin save. Unknown keys are ignored, missing keys keep their current value.
     *
     * @return array{0: array, 1: array<string, string>} [the full value to save, errors]
     */
    public function normalise(array $in): array
    {
        $cur = $this->get();
        $errors = [];

        if (array_key_exists('enabled', $in)) {
            $cur['enabled'] = filter_var($in['enabled'], FILTER_VALIDATE_BOOLEAN);
        }
        if (array_key_exists('paid_key', $in)) {
            $cur['paid_key'] = filter_var($in['paid_key'], FILTER_VALIDATE_BOOLEAN);
        }
        if (array_key_exists('allow_user_ids', $in)) {
            if (! is_array($in['allow_user_ids'])) {
                $errors['allow_user_ids'] = 'قائمة الحسابات لازم تكون أرقام.';
            } else {
                $ids = array_values(array_unique(array_map('intval', array_filter($in['allow_user_ids'], fn ($v) => is_numeric($v) && (int) $v > 0))));
                if (count($ids) > 200) {
                    $errors['allow_user_ids'] = 'أكثر من 200 حساب.';
                }
                $cur['allow_user_ids'] = $ids;
            }
        }
        foreach (['live_model', 'text_model'] as $k) {
            if (array_key_exists($k, $in)) {
                $v = trim((string) $in[$k]);
                if (! preg_match('/^[a-z0-9][a-z0-9.\-]{2,60}$/', $v)) {
                    $errors[$k] = 'اسم النموذج غير صالح.';
                } else {
                    $cur[$k] = $v;
                }
            }
        }
        foreach (['call_max_seconds' => [60, 900], 'per_user_daily_sessions' => [1, 500], 'global_daily_sessions' => [1, 5000], 'recording_days' => [7, 365]] as $k => [$min, $max]) {
            if (array_key_exists($k, $in)) {
                if (! is_numeric($in[$k]) || (int) $in[$k] < $min || (int) $in[$k] > $max) {
                    $errors[$k] = "القيمة لازم بين $min و $max.";
                } else {
                    $cur[$k] = (int) $in[$k];
                }
            }
        }
        foreach (['opening_line' => self::DEFAULT_OPENING, 'call_opening_line' => self::DEFAULT_CALL_OPENING, 'blind_opening_line' => self::DEFAULT_BLIND_OPENING] as $k => $default) {
            if (array_key_exists($k, $in)) {
                [$line, $lineError] = self::normaliseOpening($in[$k], $default);
                if ($lineError !== null) {
                    $errors[$k] = $lineError;
                } else {
                    $cur[$k] = $line;
                }
            }
        }
        if (array_key_exists('transfer_busy_percent', $in)) {
            if (! is_numeric($in['transfer_busy_percent']) || (int) $in['transfer_busy_percent'] < 0 || (int) $in['transfer_busy_percent'] > 90) {
                $errors['transfer_busy_percent'] = 'نسبة «مشغول» من 0 لين 90.';
            } else {
                $cur['transfer_busy_percent'] = (int) $in['transfer_busy_percent'];
            }
        }
        if (array_key_exists('knowledge_notes', $in)) {
            [$notes, $notesError] = AssistantKnowledge::normaliseNotes($in['knowledge_notes']);
            if ($notesError !== null) {
                $errors['knowledge_notes'] = $notesError;
            } else {
                $cur['knowledge_notes'] = $notes;
            }
        }
        foreach (['usd_office_text' => 300, 'usd_phone' => 30] as $k => $max) {
            if (array_key_exists($k, $in)) {
                $v = trim((string) preg_replace('/\s+/u', ' ', strip_tags((string) ($in[$k] ?? ''))));
                if (mb_strlen($v) > $max) {
                    $errors[$k] = "النص {$max} حرف بالكثير.";
                } elseif ($k === 'usd_phone' && $v !== '' && ! preg_match('/^\+?[0-9 ()-]{6,20}$/', $v)) {
                    $errors[$k] = 'الرقم أرقام بس.';
                } else {
                    $cur[$k] = $v;
                }
            }
        }
        if (array_key_exists('blind_offer', $in)) {
            [$offer, $offerError] = self::normaliseBlindOffer($in['blind_offer'], true);
            if ($offerError !== null) {
                $errors['blind_offer'] = $offerError;
            } else {
                $cur['blind_offer'] = $offer;
            }
        }
        if (array_key_exists('ringtone', $in)) {
            $rt = (string) $in['ringtone'];
            if (! preg_match(self::RINGTONE_ID, $rt) || ($rt !== 'ring1' && ! \Illuminate\Support\Facades\DB::table('assistant_ringtones')->where('rid', $rt)->exists())) {
                $errors['ringtone'] = 'النغمة مش موجودة.';
            } else {
                $cur['ringtone'] = $in['ringtone'];
            }
        }
        if (array_key_exists('style_rules', $in)) {
            [$rules, $rulesError] = self::normaliseRules($in['style_rules']);
            if ($rulesError !== null) {
                $errors['style_rules'] = $rulesError;
            } else {
                $cur['style_rules'] = $rules;
            }
        }
        if (array_key_exists('team', $in)) {
            [$team, $teamError] = $this->normaliseTeam($in['team'], $cur['team']);
            if ($teamError !== null) {
                $errors['team'] = $teamError;
            } else {
                $cur['team'] = $team;
            }
        }

        return [$cur, $errors];
    }

    /**
     * One opening sentence from Admin: tags stripped, one line, 300 characters at most, only {name} and {agent} as
     * placeholders. Empty = back to the default.
     *
     * @return array{0: string, 1: ?string}
     */
    public static function normaliseOpening(mixed $v, string $default): array
    {
        if ($v !== null && ! is_string($v)) {
            return [$default, 'بداية الكلام لازم تكون نص.'];
        }
        $line = html_entity_decode(strip_tags((string) $v), ENT_QUOTES | ENT_HTML5, 'UTF-8');
        $line = trim((string) preg_replace('/[\p{Cc}\p{Cf}\s]+/u', ' ', strip_tags($line)));
        if ($line === '') {
            return [$default, null];
        }
        if (mb_strlen($line) > self::OPENING_MAX) {
            return [$default, 'بداية الكلام ' . self::OPENING_MAX . ' حرف بالكثير.'];
        }
        $rest = (string) preg_replace('/\{(name|agent)\}/', '', $line);
        if (str_contains($rest, '{') || str_contains($rest, '}')) {
            return [$default, 'استعمل {name} و {agent} بس بين الأقواس.'];
        }

        return [$line, null];
    }

    /**
     * The blind customers' offer: enabled, kind free_delivery | delivery_percent, value 1..100 (percent), first_orders 1..50,
     * ends_at (ISO date-time or null), text (200 characters, no tags). $strict = an Admin save (errors), else a stored value
     * read back (anything broken falls back to the default).
     *
     * @return array{0: array, 1: ?string}
     */
    public static function normaliseBlindOffer(mixed $v, bool $strict = false): array
    {
        $d = self::BLIND_OFFER;
        if (! is_array($v)) {
            return [$d, $strict ? 'عرض المكفوفين لازم يكون قائمة إعدادات.' : null];
        }
        $out = $d;
        $out['enabled'] = filter_var($v['enabled'] ?? false, FILTER_VALIDATE_BOOLEAN);
        $kind = (string) ($v['kind'] ?? $d['kind']);
        if (! in_array($kind, self::BLIND_OFFER_KINDS, true)) {
            return [$d, $strict ? 'نوع العرض: توصيل مجاني ولا نسبة من التوصيل.' : null];
        }
        $out['kind'] = $kind;
        $value = $v['value'] ?? 0;
        if ($kind === 'delivery_percent' && (! is_numeric($value) || (float) $value < 1 || (float) $value > 100)) {
            if ($strict) {
                return [$d, 'نسبة الخصم من التوصيل من 1 لين 100.'];
            }
            $value = 0;
        }
        $out['value'] = $kind === 'delivery_percent' ? round((float) $value, 2) : 0;
        $n = $v['first_orders'] ?? $d['first_orders'];
        if (! is_numeric($n) || (int) $n < 1 || (int) $n > 50) {
            if ($strict) {
                return [$d, 'عدد الطلبات الأولى من 1 لين 50.'];
            }
            $n = $d['first_orders'];
        }
        $out['first_orders'] = (int) $n;
        $ends = $v['ends_at'] ?? null;
        if ($ends !== null && $ends !== '') {
            $t = is_string($ends) ? strtotime($ends) : false;
            if ($t === false) {
                if ($strict) {
                    return [$d, 'تاريخ نهاية العرض مش مفهوم.'];
                }
            } else {
                $out['ends_at'] = gmdate('Y-m-d\TH:i:s\Z', $t);
            }
        }
        $text = trim((string) preg_replace('/[\p{Cc}\p{Cf}\s]+/u', ' ', strip_tags(html_entity_decode(strip_tags((string) ($v['text'] ?? '')), ENT_QUOTES | ENT_HTML5, 'UTF-8'))));
        if (mb_strlen($text) > 200) {
            if ($strict) {
                return [$d, 'نص العرض 200 حرف بالكثير.'];
            }
            $text = mb_substr($text, 0, 200);
        }
        $out['text'] = $text;

        return [$out, null];
    }

    /** The opening with its placeholders filled: {name} = first name or «حبيبنا», {agent} = the team member. */
    public static function renderOpening(string $template, string $first, string $agent): string
    {
        $first = trim($first);

        return strtr($template, ['{name}' => $first !== '' ? $first : 'حبيبنا', '{agent}' => trim($agent)]);
    }

    /** @return array{0: list<array>, 1: ?string} */
    public static function normaliseRules(mixed $rows): array
    {
        if (! is_array($rows) || count($rows) > 100) {
            return [[], 'القواعد لازم قائمة (100 بالكثير).'];
        }
        $out = [];
        $seen = [];
        foreach (array_values($rows) as $r) {
            $text = is_array($r) ? trim((string) preg_replace('/\s+/u', ' ', (string) ($r['text'] ?? ''))) : '';
            if ($text === '') {
                continue;
            }
            if (mb_strlen($text) > 300) {
                return [[], 'كل قاعدة 300 حرف بالكثير.'];
            }
            $kind = in_array($r['kind'] ?? '', ['avoid', 'say', 'know'], true) ? $r['kind'] : 'know';
            $key = $kind . '|' . ArabicText::normalize($text);
            if (isset($seen[$key])) {
                continue;
            }
            $seen[$key] = true;
            $id = is_string($r['id'] ?? null) && preg_match('/^[a-z0-9]{6,16}$/', $r['id']) ? $r['id'] : substr(md5($key . microtime()), 0, 10);
            $out[] = ['id' => $id, 'kind' => $kind, 'text' => $text, 'at' => is_string($r['at'] ?? null) ? mb_substr($r['at'], 0, 30) : now()->toIso8601String()];
        }

        return [$out, null];
    }

    /** @return array{0: array, 1: ?string} */
    private function normaliseTeam(mixed $rows, array $current): array
    {
        if (! is_array($rows) || count($rows) < 1 || count($rows) > 8) {
            return [[], 'الفريق لازم من 1 لـ 8.'];
        }
        $photos = collect($current)->mapWithKeys(fn ($a) => [(string) ($a['id'] ?? '') => ($a['photo_url'] ?? null) === self::defaultPhoto((string) ($a['id'] ?? '')) ? null : ($a['photo_url'] ?? null)])->all();
        $used = [];
        $clean = [];
        foreach (array_values($rows) as $r) {
            if (! is_array($r)) {
                return [[], 'صف غير صالح في الفريق.'];
            }
            $name = trim((string) preg_replace('/\s+/u', ' ', (string) ($r['name'] ?? '')));
            if ($name === '' || mb_strlen($name) > 20) {
                return [[], 'كل اسم لازم من 1 لـ 20 حرف.'];
            }
            $voice = (string) ($r['voice'] ?? '');
            if (! in_array($voice, self::VOICES, true)) {
                return [[], 'الصوت غير معروف: ' . mb_substr($voice, 0, 20)];
            }
            $gender = (string) ($r['gender'] ?? 'm');
            if (! in_array($gender, ['m', 'f'], true)) {
                return [[], 'النوع لازم m أو f.'];
            }
            $id = (string) ($r['id'] ?? '');
            if (! preg_match('/^a\d{1,2}$/', $id) || isset($used[$id])) {
                $id = '';
            }
            $clean[] = [
                'id' => $id,
                'name' => $name,
                'gender' => $gender,
                'voice' => $voice,
                'style' => mb_substr(trim((string) ($r['style'] ?? '')), 0, 30),
                'upsell' => filter_var($r['upsell'] ?? false, FILTER_VALIDATE_BOOLEAN),
                'on' => filter_var($r['on'] ?? true, FILTER_VALIDATE_BOOLEAN),
                // only a photo we stored (POST .../photo); a row may also clear it with null
                'photo_url' => $id !== '' && array_key_exists('photo_url', $r) && $r['photo_url'] === null ? null : ($id !== '' ? ($photos[$id] ?? null) : null),
            ];
            if ($id !== '') {
                $used[$id] = true;
            }
        }
        foreach ($clean as &$a) {                                       // new rows get the next free id
            if ($a['id'] === '') {
                for ($n = 1; isset($used['a' . $n]); $n++) {
                }
                $a['id'] = 'a' . $n;
                $used[$a['id']] = true;
            }
        }
        unset($a);
        if (! array_filter($clean, fn ($a) => $a['on'])) {
            return [[], 'لازم واحد على الأقل مفعّل.'];
        }

        return [$clean, null];
    }

    public function save(array $value): array
    {
        // a default picture is never stored: it is recomputed on read, so only uploads live in the setting
        foreach ($value['team'] ?? [] as $i => $a) {
            if (is_array($a) && ($a['photo_url'] ?? null) !== null && $a['photo_url'] === self::defaultPhoto((string) ($a['id'] ?? ''))) {
                $value['team'][$i]['photo_url'] = null;
            }
        }
        Setting::updateOrCreate(['key' => self::KEY], ['value' => $value]);

        return $this->get();
    }

    public function setPhoto(string $agentId, ?string $url): ?array
    {
        $s = $this->get();
        $found = null;
        foreach ($s['team'] as &$a) {
            if (($a['id'] ?? null) === $agentId) {
                $a['photo_url'] = $url;
                $found = $a;
            }
        }
        unset($a);
        if ($found !== null) {
            $this->save($s);
        }

        return $found;
    }
}
