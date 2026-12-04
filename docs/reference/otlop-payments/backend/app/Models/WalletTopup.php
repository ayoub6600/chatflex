<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * A bank-card (Moamalat) wallet top-up attempt. Moves no money by itself: MoamalatTopUpService credits the wallet
 * through WalletLedgerService once the gateway's own record confirms the payment.
 */
class WalletTopup extends Model
{
    public const PENDING = 'pending';
    public const PAID = 'paid';
    public const FAILED = 'failed';
    public const CANCELLED = 'cancelled';
    public const NEEDS_REVIEW = 'needs_review';

    protected $table = 'wallet_topups';

    public $incrementing = false;
    protected $keyType = 'string';

    protected $fillable = [
        'id', 'user_id', 'gateway', 'merchant_reference', 'amount', 'amount_minor', 'currency', 'status',
    ];

    protected $hidden = ['callback_payload'];

    protected $casts = [
        'amount' => 'float',
        'amount_minor' => 'integer',
        'gateway_check_count' => 'integer',
        'callback_signature_ok' => 'boolean',
        'gateway_checked_at' => 'datetime',
        'next_check_at' => 'datetime',
        'callback_received_at' => 'datetime',
        'credited_at' => 'datetime',
        'customer_notified_at' => 'datetime',
        'resolved_at' => 'datetime',
    ];

    public function user()
    {
        return $this->belongsTo(OtlopUser::class, 'user_id');
    }
}
