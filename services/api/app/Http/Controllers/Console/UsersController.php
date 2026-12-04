<?php

namespace App\Http\Controllers\Console;

use App\Domains\Billing\Wallet;
use App\Domains\Identity\AccountMail;
use App\Models\User;
use App\Notifications\AccountPasswordReset;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Password;

/** Customer accounts: search, profile, plan balance and owner actions. */
class UsersController extends ConsoleController
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate([
            'search' => ['sometimes', 'nullable', 'string', 'max:120'],
            'filter' => ['sometimes', 'nullable', 'in:all,subscribed,unverified,suspended,admins'],
        ]);
        $query = DB::table('users as u')->orderByDesc('u.id')->select(['u.id', 'u.name', 'u.email', 'u.email_verified_at', 'u.is_admin', 'u.suspended_at', 'u.created_at'])
            ->selectSub(DB::table('conversations')->whereColumn('user_id', 'u.id')->selectRaw('COUNT(*)'), 'conversations_count')
            ->selectSub(DB::table('subscriptions')->whereColumn('user_id', 'u.id')->where('ends_at', '>', now())->selectRaw('COALESCE(SUM(units_remaining), 0)'), 'units_remaining');
        if (filled($data['search'] ?? null)) {
            $term = $this->like($data['search']);
            $query->where(fn ($q) => $q->where('u.email', 'like', $term)->orWhere('u.name', 'like', $term));
        }
        match ($data['filter'] ?? 'all') {
            'subscribed' => $query->whereExists(fn ($q) => $q->from('subscriptions')->whereColumn('user_id', 'u.id')->where('ends_at', '>', now())),
            'unverified' => $query->whereNull('u.email_verified_at'),
            'suspended' => $query->whereNotNull('u.suspended_at'),
            'admins' => $query->where('u.is_admin', true),
            default => null,
        };

        return $this->json($this->paginate($query, $request, fn ($user) => $this->shape($user)));
    }

    public function show(int $id, Wallet $wallet): JsonResponse
    {
        $user = DB::table('users')->find($id);
        abort_unless($user, 404);
        $conversations = DB::table('conversations as c')->where('c.user_id', $id)->orderByDesc('c.updated_at')->limit(10)
            ->get(['c.id', 'c.title', 'c.updated_at'])
            ->map(fn ($row) => ['id' => (int) $row->id, 'title' => $row->title, 'updated_at' => $this->iso($row->updated_at),
                'messages_count' => DB::table('messages')->where('conversation_id', $row->id)->count()]);
        $subscriptions = DB::table('subscriptions as s')->join('plans as p', 'p.id', '=', 's.plan_id')->where('s.user_id', $id)
            ->orderByDesc('s.id')->limit(20)
            ->get(['s.id', 'p.code', 'p.name_ar', 'p.name_en', 's.starts_at', 's.ends_at', 's.units_granted', 's.units_remaining', 's.price_minor', 's.source', 's.source_ref'])
            ->map(fn ($row) => [
                'id' => (int) $row->id, 'plan_code' => $row->code, 'name_ar' => $row->name_ar, 'name_en' => $row->name_en,
                'starts_at' => $this->iso($row->starts_at), 'ends_at' => $this->iso($row->ends_at),
                'active' => now()->lt($row->ends_at), 'units_granted' => (int) $row->units_granted, 'units_remaining' => (int) $row->units_remaining,
                'price_minor' => (int) $row->price_minor, 'source' => $row->source, 'source_ref' => $row->source_ref,
            ]);
        $ledger = DB::table('ledger_entries')->where('user_id', $id)->orderByDesc('id')->limit(30)
            ->get(['id', 'kind', 'units', 'reason', 'created_at'])
            ->map(fn ($row) => ['id' => (int) $row->id, 'kind' => $row->kind, 'units' => (int) $row->units, 'reason' => $row->reason, 'created_at' => $this->iso($row->created_at)]);
        $usage = DB::table('conversation_requests as r')->join('conversations as c', 'c.id', '=', 'r.conversation_id')->where('c.user_id', $id)
            ->selectRaw('COUNT(*) AS requests, COALESCE(SUM(r.input_tokens), 0) AS input_tokens, COALESCE(SUM(r.output_tokens), 0) AS output_tokens')->first();

        return $this->json(['data' => $this->shape($user) + [
            'suspended_reason' => $user->suspended_reason,
            'wallet' => $wallet->summary($id),
            'subscriptions' => $subscriptions,
            'ledger' => $ledger,
            'conversations' => $conversations,
            'usage' => ['requests' => (int) $usage->requests, 'input_tokens' => (int) $usage->input_tokens, 'output_tokens' => (int) $usage->output_tokens],
            'devices' => DB::table('personal_access_tokens')->where('tokenable_type', User::class)->where('tokenable_id', $id)
                ->where(fn ($q) => $q->whereNull('expires_at')->orWhere('expires_at', '>', now()))->count(),
        ]]);
    }

    public function suspend(Request $request, int $id): JsonResponse
    {
        $data = $request->validate(['reason' => ['required', 'string', 'max:200']]);
        $user = User::findOrFail($id);
        if ($user->is_admin || $user->id === Auth::guard('web')->id()) {
            return $this->json(['code' => 'cannot_suspend_admin'], 422);
        }
        DB::transaction(function () use ($user, $data) {
            $user->forceFill(['suspended_at' => now(), 'suspended_reason' => $data['reason']])->save();
            $user->tokens()->delete();
            $this->audit('user.suspended', ['user_id' => $user->id, 'reason' => $data['reason']]);
        });

        return $this->json(['data' => $this->shape(DB::table('users')->find($id))]);
    }

    public function unsuspend(int $id): JsonResponse
    {
        $user = User::findOrFail($id);
        DB::transaction(function () use ($user) {
            $user->forceFill(['suspended_at' => null, 'suspended_reason' => null])->save();
            $this->audit('user.unsuspended', ['user_id' => $user->id]);
        });

        return $this->json(['data' => $this->shape(DB::table('users')->find($id))]);
    }

    public function verifyEmail(int $id): JsonResponse
    {
        $user = User::findOrFail($id);
        if (! $user->hasVerifiedEmail()) {
            DB::transaction(function () use ($user) {
                $user->markEmailAsVerified();
                $this->audit('user.email_verified', ['user_id' => $user->id]);
            });
        }

        return $this->json(['data' => $this->shape(DB::table('users')->find($id))]);
    }

    /** Signs the customer out of every device. */
    public function revokeSessions(int $id): JsonResponse
    {
        $user = User::findOrFail($id);
        $count = $user->tokens()->delete();
        $this->audit('user.sessions_revoked', ['user_id' => $user->id, 'count' => $count]);

        return $this->json(['data' => ['revoked' => $count]]);
    }

    /** Emails the customer a password reset link (needs account mail configured on the server). */
    public function sendPasswordReset(int $id): JsonResponse
    {
        $user = User::findOrFail($id);
        if (! AccountMail::available()) {
            return $this->json(['code' => 'mail_unavailable'], 422);
        }
        $status = Password::broker('users')->sendResetLink(['email' => $user->email], function (User $user, string $token): void {
            $user->notify((new AccountPasswordReset($token))->locale('ar'));
        });
        $this->audit('user.password_reset_sent', ['user_id' => $user->id]);

        return $this->json(['data' => ['sent' => $status === Password::RESET_LINK_SENT]]);
    }

    /** Adds or removes message units on the customer's active subscription ending last. */
    public function adjustUnits(Request $request, int $id, Wallet $wallet): JsonResponse
    {
        $data = $request->validate([
            'units' => ['required', 'integer', 'between:-100000,100000', 'not_in:0'],
            'reason' => ['required', 'string', 'max:100'],
        ]);
        abort_unless(DB::table('users')->where('id', $id)->exists(), 404);
        $ownerId = Auth::guard('web')->id();
        $result = DB::transaction(function () use ($id, $data, $ownerId) {
            $subscription = DB::table('subscriptions')->where('user_id', $id)->where('ends_at', '>', now())
                ->orderByDesc('ends_at')->orderByDesc('id')->lockForUpdate()->first();
            if (! $subscription) {
                return 'no_active_subscription';
            }
            $units = $data['units'] < 0 ? -min(-$data['units'], (int) $subscription->units_remaining) : $data['units'];
            if ($units === 0) {
                return 'nothing_to_remove';
            }
            DB::table('subscriptions')->where('id', $subscription->id)->update([
                'units_remaining' => (int) $subscription->units_remaining + $units,
                'units_granted' => (int) $subscription->units_granted + max(0, $units), 'updated_at' => now(),
            ]);
            DB::table('ledger_entries')->insert([
                'user_id' => $id, 'subscription_id' => $subscription->id, 'kind' => 'adjust', 'units' => $units,
                'reason' => mb_substr('owner:'.$data['reason'], 0, 120), 'created_by' => $ownerId, 'created_at' => now(),
            ]);
            $this->audit('billing.units.adjusted', ['user_id' => $id, 'subscription_id' => $subscription->id, 'units' => $units, 'reason' => $data['reason']]);

            return null;
        });
        if ($result !== null) {
            return $this->json(['code' => $result], 422);
        }

        return $this->json(['data' => $wallet->summary($id)]);
    }

    /** Ends a subscription now and removes its remaining units. */
    public function cancelSubscription(Request $request, int $id, int $subscriptionId, Wallet $wallet): JsonResponse
    {
        $data = $request->validate(['reason' => ['required', 'string', 'max:100']]);
        $ownerId = Auth::guard('web')->id();
        DB::transaction(function () use ($id, $subscriptionId, $data, $ownerId) {
            $subscription = DB::table('subscriptions')->where('id', $subscriptionId)->where('user_id', $id)->lockForUpdate()->first();
            abort_unless($subscription, 404);
            abort_unless(now()->lt($subscription->ends_at), 422, 'Subscription already ended.');
            DB::table('subscriptions')->where('id', $subscriptionId)->update(['ends_at' => now(), 'units_remaining' => 0, 'updated_at' => now()]);
            if ((int) $subscription->units_remaining > 0) {
                DB::table('ledger_entries')->insert([
                    'user_id' => $id, 'subscription_id' => $subscriptionId, 'kind' => 'cancel', 'units' => -(int) $subscription->units_remaining,
                    'reason' => mb_substr('owner:'.$data['reason'], 0, 120), 'created_by' => $ownerId, 'created_at' => now(),
                ]);
            }
            $this->audit('billing.subscription.cancelled', ['user_id' => $id, 'subscription_id' => $subscriptionId, 'reason' => $data['reason']]);
        });

        return $this->json(['data' => $wallet->summary($id)]);
    }

    /** @return array<string, mixed> */
    private function shape(object $user): array
    {
        return [
            'id' => (int) $user->id, 'name' => $user->name, 'email' => $user->email,
            'verified' => $user->email_verified_at !== null, 'is_admin' => (bool) $user->is_admin,
            'suspended' => ($user->suspended_at ?? null) !== null, 'created_at' => $this->iso($user->created_at),
            'conversations_count' => isset($user->conversations_count) ? (int) $user->conversations_count : null,
            'units_remaining' => isset($user->units_remaining) ? (int) $user->units_remaining : null,
        ];
    }
}
