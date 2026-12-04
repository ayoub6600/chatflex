<?php

namespace App\Services\Payment;

use App\Models\LypayTopup;
use RuntimeException;

/** A refused LYPay step; $reason is the machine reason the apps read, $topup the request concerned (when there is one). */
class LypayException extends RuntimeException
{
    public function __construct(public readonly string $reason, public readonly ?LypayTopup $topup = null)
    {
        parent::__construct($reason);
    }
}
