<?php

namespace App\Models;

use Database\Factories\ConversationFactory;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Conversation extends Model
{
    protected $fillable = ['title'];

    public function messages(): HasMany
    {
        return $this->hasMany(Message::class);
    }

    /** @use HasFactory<ConversationFactory> */
    use HasFactory;
}
