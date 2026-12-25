<?php

namespace App\Domains\Monitoring;

use Illuminate\Support\Facades\DB;
use Throwable;

/**
 * A light, self-hosted error tracker: the same problem is one row with a counter,
 * so the owner can see what customers hit, how often, and note the cause and fix.
 */
final class AppErrors
{
    /** New ones of these reach the owner's phone at once; anything else when it repeats this often. */
    private const URGENT = ['exception', 'crash', 'app_died'];

    private const REPEATS = [25, 250];

    /** @param array<string, mixed> $context */
    public static function record(string $source, string $kind, ?string $code, ?string $message, array $context = [], ?int $userId = null,
        ?string $platform = null, ?string $appVersion = null): void
    {
        try {
            $message = mb_substr(trim((string) $message), 0, 500);
            // Numbers and ids change from one hit to the next; the problem stays the same.
            $shape = preg_replace('/\d+/', '#', mb_strtolower($message)) ?? $message;
            $fingerprint = hash('sha256', implode('|', [$source, $kind, (string) $code, mb_substr($shape, 0, 160)]));
            $now = now();
            $updated = DB::table('app_errors')->where('fingerprint', $fingerprint)->update([
                'count' => DB::raw('count + 1'), 'last_seen_at' => $now, 'message' => $message,
                'user_id' => $userId, 'platform' => $platform, 'app_version' => $appVersion,
                'context' => $context === [] ? null : json_encode($context, JSON_UNESCAPED_UNICODE),
                // A fixed problem that comes back opens again.
                'status' => DB::raw("CASE WHEN status = 'resolved' THEN 'open' ELSE status END"),
                'updated_at' => $now,
            ]);
            if ($updated > 0) {
                $count = (int) DB::table('app_errors')->where('fingerprint', $fingerprint)->where('status', 'open')->value('count');
                if (in_array($count, self::REPEATS, true)) {
                    OwnerAlerts::error($fingerprint, $source, $message, $count);
                }
            }
            if ($updated === 0) {
                DB::table('app_errors')->insert([
                    'fingerprint' => $fingerprint, 'source' => mb_substr($source, 0, 16), 'kind' => mb_substr($kind, 0, 40),
                    'code' => $code === null ? null : mb_substr($code, 0, 80), 'message' => $message, 'count' => 1,
                    'user_id' => $userId, 'platform' => $platform === null ? null : mb_substr($platform, 0, 40),
                    'app_version' => $appVersion === null ? null : mb_substr($appVersion, 0, 40),
                    'context' => $context === [] ? null : json_encode($context, JSON_UNESCAPED_UNICODE),
                    'status' => 'open', 'first_seen_at' => $now, 'last_seen_at' => $now, 'created_at' => $now, 'updated_at' => $now,
                ]);
                if (in_array($kind, self::URGENT, true)) {
                    OwnerAlerts::error($fingerprint, $source, $message, 1);
                }
            }
        } catch (Throwable) {
            // Tracking must never break the request it watches.
        }
    }

    public static function exception(Throwable $e): void
    {
        $request = request();
        self::record('server', 'exception', class_basename($e), $e->getMessage(), [
            'where' => basename($e->getFile()).':'.$e->getLine(),
            'path' => $request?->path(),
        ], $request?->user()?->id);
    }
}
