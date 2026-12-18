<?php

namespace App\Models;

use Database\Factories\MessageFactory;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;

class Message extends Model
{
    protected $fillable = ['role', 'content', 'reaction'];

    protected $casts = ['on_device' => 'boolean'];

    /** @use HasFactory<MessageFactory> */
    use HasFactory;
}
