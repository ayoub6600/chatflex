<?php

namespace App\Domains\Identity;

use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Storage;

/**
 * Deletes a customer's account and everything that belongs to it, as Apple
 * (guideline 5.1.1(v)) and Google Play require: chats, photos, receipts,
 * memory, wallet, linked apps, devices and sign-ins.
 *
 * Most rows go with the user through cascading foreign keys. This class
 * removes what a foreign key can't reach: files on disk, sign-in tokens,
 * web sessions, reset tokens, and rows that would otherwise only lose
 * their owner (errors and unanswered requests that still hold their words).
 */
final class AccountDeletion
{
    /** The owner's account runs the whole platform and is never deleted from the app. */
    public static function allowed(User $user): bool
    {
        return ! (bool) $user->is_admin;
    }

    public function delete(User $user): void
    {
        $conversations = DB::table('conversations')->where('user_id', $user->id)->pluck('id')->all();
        $files = $this->files($user, $conversations);

        DB::transaction(function () use ($user): void {
            $user->tokens()->delete();
            DB::table('sessions')->where('user_id', $user->id)->delete();
            DB::table('password_reset_tokens')->where('email', $user->email)->delete();
            foreach (['app_errors', 'unmet_requests'] as $table) {
                if (Schema::hasTable($table) && Schema::hasColumn($table, 'user_id')) {
                    DB::table($table)->where('user_id', $user->id)->delete();
                }
            }
            $user->delete();
        });

        // Files only go once the database no longer points at them.
        $disk = Storage::disk('local');
        foreach ($conversations as $id) {
            $disk->deleteDirectory('chat-images/'.$id);
        }
        foreach ($files as $path) {
            $disk->delete($path);
        }
    }

    /**
     * Receipts they uploaded, and pictures or documents made for them in chat.
     *
     * @param  list<int>  $conversations
     * @return list<string>
     */
    private function files(User $user, array $conversations): array
    {
        $paths = [];
        if (Schema::hasTable('lypay_requests')) {
            $paths = DB::table('lypay_requests')->where('user_id', $user->id)->whereNotNull('receipt_path')->pluck('receipt_path')->all();
        }
        if (Schema::hasTable('nano_libo_samples')) {
            // Pictures kept for Nano Libo's training go with the account.
            array_push($paths, ...DB::table('nano_libo_samples')->where('user_id', $user->id)->pluck('path')->all());
        }
        if ($conversations === []) {
            return $paths;
        }
        DB::table('messages')->whereIn('conversation_id', $conversations)->where('role', 'assistant')
            ->where(fn ($query) => $query->where('content', 'like', '%/api/v1/pictures/%')->orWhere('content', 'like', '%/api/v1/files/%'))
            ->orderBy('id')->select(['id', 'content'])
            ->chunkById(200, function ($messages) use (&$paths): void {
                foreach ($messages as $message) {
                    preg_match_all('#/api/v1/pictures/([a-z0-9]{40}\.(?:jpg|png|webp))#', (string) $message->content, $pictures);
                    preg_match_all('#/api/v1/files/([A-Za-z0-9._-]{8,120})#', (string) $message->content, $documents);
                    foreach ($pictures[1] as $name) {
                        $paths[] = 'generated/'.$name;
                    }
                    foreach ($documents[1] as $name) {
                        if (! str_contains($name, '..')) {
                            $paths[] = 'generated/files/'.$name;
                        }
                    }
                }
            });

        return array_values(array_unique($paths));
    }
}
