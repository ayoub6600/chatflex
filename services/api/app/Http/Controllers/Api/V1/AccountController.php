<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Identity\AccountDeletion;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** «احذف حسابي»: the customer deletes their own account and all its data, right away. */
class AccountController extends Controller
{
    public function destroy(Request $request, AccountDeletion $deletion): JsonResponse
    {
        // The app asks them to type the word so a stray tap never deletes an account.
        $request->validate(['confirm' => ['required', 'string', 'in:حذف,DELETE,delete']]);
        $user = $request->user();
        if (! AccountDeletion::allowed($user)) {
            return response()->json(['code' => 'owner_account', 'message' => 'حساب المالك ما ينحذفش من التطبيق.'], 403);
        }
        $deletion->delete($user);

        return response()->json(null, 204);
    }
}
