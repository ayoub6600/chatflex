<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/** One «شحن بتحويل LYPay» request (see App\Services\Payment\LypayTopUpService). */
class LypayTopup extends Model
{
    public const SENT = 'sent';
    public const CHECKING = 'checking';
    public const APPROVED = 'approved';
    public const REJECTED = 'rejected';

    public const OPEN = [self::SENT, self::CHECKING];

    protected $table = 'lypay_topups';

    protected $guarded = ['id'];

    protected $casts = [
        'amount_claimed' => 'float',
        'amount_credited' => 'float',
        'ocr_amount' => 'float',
        'checking_at' => 'datetime',
        'reviewed_at' => 'datetime',
        'reminded_at' => 'datetime',
    ];

    public function user()
    {
        return $this->belongsTo(OtlopUser::class, 'user_id');
    }

    public function isOpen(): bool
    {
        return in_array($this->status, self::OPEN, true);
    }
}
