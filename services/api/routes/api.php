<?php

use App\Http\Controllers\Api\V1\AccountController;
use App\Http\Controllers\Api\V1\AccountRecoveryController;
use App\Http\Controllers\Api\V1\AgentTaskController;
use App\Http\Controllers\Api\V1\AppErrorController;
use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\BillingController;
use App\Http\Controllers\Api\V1\CardPaymentController;
use App\Http\Controllers\Api\V1\ChatShareController;
use App\Http\Controllers\Api\V1\ConversationController;
use App\Http\Controllers\Api\V1\DemoInvoiceController;
use App\Http\Controllers\Api\V1\DemoQuoteController;
use App\Http\Controllers\Api\V1\DesktopController;
use App\Http\Controllers\Api\V1\DictationController;
use App\Http\Controllers\Api\V1\ExpenseController;
use App\Http\Controllers\Api\V1\GuestChatController;
use App\Http\Controllers\Api\V1\HealthController;
use App\Http\Controllers\Api\V1\LinkController;
use App\Http\Controllers\Api\V1\LiveCallController;
use App\Http\Controllers\Api\V1\LocationController;
use App\Http\Controllers\Api\V1\LypayController;
use App\Http\Controllers\Api\V1\MarketController;
use App\Http\Controllers\Api\V1\MemoryController;
use App\Http\Controllers\Api\V1\MessageFeedbackController;
use App\Http\Controllers\Api\V1\MetaInboxController;
use App\Http\Controllers\Api\V1\ModelCatalogController;
use App\Http\Controllers\Api\V1\NanoLiboFileController;
use App\Http\Controllers\Api\V1\OctopusController;
use App\Http\Controllers\Api\V1\OwnerCardsController;
use App\Http\Controllers\Api\V1\PicturesController;
use App\Http\Controllers\Api\V1\PushDeviceController;
use App\Http\Controllers\Api\V1\ReferralController;
use App\Http\Controllers\Api\V1\SafetyController;
use App\Http\Controllers\Api\V1\SessionsController;
use App\Http\Controllers\Api\V1\ShopController;
use App\Http\Controllers\Api\V1\SocialAuthController;
use App\Http\Controllers\Api\V1\SpeechController;
use App\Http\Controllers\Api\V1\StudyBankController;
use App\Http\Controllers\Api\V1\StudyController;
use App\Http\Controllers\Api\V1\StudySocialController;
use App\Http\Controllers\Api\V1\StudyTutorController;
use App\Http\Controllers\Api\V1\TrainingConsentController;
use App\Http\Controllers\Api\V1\UsageController;
use App\Http\Controllers\Api\V1\WhatsAppController;
use App\Http\Controllers\MoamalatCheckoutController;
use App\Http\Middleware\EnsureAccountActive;
use App\Http\Middleware\RequireSecureAuthTransport;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function (): void {
    Route::get('/app/update-policy', function (Request $request) {
        $data = $request->validate(['platform' => ['required', 'in:android,ios,macos,windows']]);
        $policy = config('chatflex.updates.'.$data['platform']);

        return response()->json(['data' => ['min_build' => max(0, (int) $policy['min_build']), 'url' => $policy['url']]])
            ->header('Cache-Control', 'no-store');
    })->middleware('throttle:60,1');
    Route::get('/health', HealthController::class);
    Route::get('/pictures/{name}', [ConversationController::class, 'picture'])->middleware('throttle:240,1');
    Route::get('/files/{name}', [ConversationController::class, 'file'])->middleware('throttle:120,1');
    // For fal and our own GPU only: the address is signed and expires.
    Route::get('/nano-libo/{name}.safetensors', [NanoLiboFileController::class, 'lora'])->where('name', 'nano-libo-v\d+')->middleware('signed:relative')->name('nano-libo.lora');
    Route::get('/models', ModelCatalogController::class);
    Route::get('/shared/{token}', [ChatShareController::class, 'show'])->where('token', '[A-Za-z0-9]{16,32}')->middleware('throttle:60,1');
    Route::get('/billing/plans', [BillingController::class, 'plans'])->middleware('throttle:60,1');
    Route::get('/market', [MarketController::class, 'show'])->middleware('throttle:60,1');
    // A visitor chats before signing up (free models, nothing saved).
    Route::post('/app-errors', [AppErrorController::class, 'store'])->middleware('throttle:30,1');
    Route::post('/guest/messages', GuestChatController::class)->middleware('throttle:guest-chat');
    // Meta's webhook for merchants' hosted WhatsApp numbers (signed with the app secret).
    Route::get('/whatsapp/webhook', [WhatsAppController::class, 'verify'])->middleware('throttle:30,1');
    Route::post('/whatsapp/webhook', [WhatsAppController::class, 'receive'])->middleware('throttle:600,1');
    // «يخدم في الزوز»: the Embedded Signup page posts Meta's code here (the signed state names the merchant).
    Route::post('/whatsapp/connect', [WhatsAppController::class, 'connect'])->middleware('throttle:10,1');
    Route::get('/meta/webhook', [MetaInboxController::class, 'verify'])->middleware('throttle:30,1');
    Route::post('/meta/webhook', [MetaInboxController::class, 'receive'])->middleware('throttle:600,1');
    Route::post('/here/{token}', [LocationController::class, 'store'])->where('token', '[A-Za-z0-9]{48}')->middleware('throttle:20,1');
    Route::get('/links/{app}/callback', [LinkController::class, 'callback'])->where('app', '[a-z]+')->middleware('throttle:20,1');
    Route::get('/auth/social/config', [SocialAuthController::class, 'config'])->middleware('throttle:60,1');
    Route::middleware(RequireSecureAuthTransport::class)->group(function (): void {
        Route::post('/auth/social', [SocialAuthController::class, 'authenticate'])->middleware('throttle:sign-in');
        Route::post('/auth/register', [AuthController::class, 'register'])->middleware('throttle:sign-in');
        Route::post('/auth/login', [AuthController::class, 'login'])->middleware('throttle:sign-in');
        Route::post('/auth/forgot-password', [AccountRecoveryController::class, 'forgot'])->middleware('throttle:5,1');
        Route::post('/auth/reset-password', [AccountRecoveryController::class, 'reset'])->middleware('throttle:5,1');
        Route::post('/auth/email/verify/{id}/{hash}', [AccountRecoveryController::class, 'verify'])
            ->whereNumber('id')->where('hash', '[a-f0-9]{40}')->middleware(['signed:relative', 'throttle:10,1'])->name('verification.verify');
    });
    Route::middleware(['auth:sanctum', EnsureAccountActive::class])->group(function (): void {
        Route::post('/auth/email/resend', [AccountRecoveryController::class, 'resend'])->middleware([RequireSecureAuthTransport::class, 'throttle:6,60']);
        Route::get('/usage', UsageController::class)->middleware('throttle:60,1');
        Route::get('/tasks', [AgentTaskController::class, 'index'])->middleware('throttle:60,1');
        Route::post('/tasks', [AgentTaskController::class, 'store'])->middleware('throttle:10,1');
        Route::post('/tasks/{id}/answer', [AgentTaskController::class, 'answer'])->whereNumber('id')->middleware('throttle:30,1');
        Route::delete('/tasks/{id}', [AgentTaskController::class, 'destroy'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/market/alerts', [MarketController::class, 'alerts'])->middleware('throttle:60,1');
        Route::post('/market/alerts', [MarketController::class, 'store'])->middleware('throttle:20,1');
        Route::post('/market/alerts/{id}/rearm', [MarketController::class, 'rearm'])->whereNumber('id')->middleware('throttle:20,1');
        Route::delete('/market/alerts/{id}', [MarketController::class, 'destroy'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/expenses', [ExpenseController::class, 'index'])->middleware('throttle:120,1');
        Route::post('/expenses', [ExpenseController::class, 'store'])->middleware('throttle:60,1');
        Route::post('/expenses/receipt', [ExpenseController::class, 'receipt'])->middleware('throttle:10,1');
        Route::patch('/expenses/{id}', [ExpenseController::class, 'update'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/expenses/{id}', [ExpenseController::class, 'destroy'])->whereNumber('id')->middleware('throttle:60,1');
        Route::put('/expenses/budget', [ExpenseController::class, 'budget'])->middleware('throttle:30,1');
        Route::get('/billing/wallet', [BillingController::class, 'wallet'])->middleware('throttle:60,1');
        Route::get('/billing/history', [BillingController::class, 'history'])->middleware('throttle:30,1');
        Route::get('/billing/ledger', [BillingController::class, 'ledger'])->middleware('throttle:30,1');
        Route::get('/referral', [ReferralController::class, 'show'])->middleware('throttle:30,1');
        Route::post('/devices', [PushDeviceController::class, 'store'])->middleware('throttle:20,1');
        Route::delete('/devices', [PushDeviceController::class, 'destroy'])->middleware('throttle:20,1');
        Route::post('/referral', [ReferralController::class, 'store'])->middleware('throttle:10,1');
        Route::post('/billing/redeem', [BillingController::class, 'redeem'])->middleware('throttle:5,1,billing-redeem');
        // «اصنع لي كروت» from the owner's chat.
        Route::get('/owner/cards/options', [OwnerCardsController::class, 'options'])->middleware('throttle:60,1');
        Route::post('/owner/cards', [OwnerCardsController::class, 'store'])->middleware('throttle:20,1');
        Route::get('/billing/card/options', [CardPaymentController::class, 'options'])->middleware('throttle:60,1');
        Route::post('/billing/card', [CardPaymentController::class, 'start'])->middleware('throttle:10,1');
        Route::get('/billing/card/{payment}', [CardPaymentController::class, 'status'])->middleware('throttle:60,1');
        Route::get('/billing/lypay', [LypayController::class, 'show'])->middleware('throttle:60,1');
        Route::post('/billing/lypay', [LypayController::class, 'store'])->middleware('throttle:6,1,billing-lypay');
        Route::get('/links', [LinkController::class, 'index'])->middleware('throttle:60,1');
        Route::post('/desktop/hello', [DesktopController::class, 'hello'])->middleware('throttle:60,1');
        Route::post('/desktop/jobs/{id}/step', [DesktopController::class, 'step'])->whereNumber('id')->middleware('throttle:120,1');
        Route::post('/desktop/jobs/cancel', [DesktopController::class, 'cancel'])->middleware('throttle:30,1');
        Route::post('/desktop/jobs/{id}/finish', [DesktopController::class, 'finish'])->whereNumber('id')->middleware('throttle:30,1');
        // «وضع الدراسة»: practice exams and summaries of notes for students.
        Route::get('/study', [StudyController::class, 'overview'])->middleware('throttle:120,1');
        Route::post('/study/quizzes', [StudyController::class, 'createQuiz'])->middleware('throttle:10,1');
        Route::get('/study/quizzes/{id}', [StudyController::class, 'showQuiz'])->whereNumber('id')->middleware('throttle:120,1');
        Route::post('/study/quizzes/{id}/answers', [StudyController::class, 'submitQuiz'])->whereNumber('id')->middleware('throttle:60,1');
        Route::post('/study/notes', [StudyController::class, 'createNote'])->middleware('throttle:6,1');
        Route::get('/study/notes/{id}', [StudyController::class, 'showNote'])->whereNumber('id')->middleware('throttle:120,1');
        Route::delete('/study/notes/{id}', [StudyController::class, 'deleteNote'])->whereNumber('id')->middleware('throttle:60,1');
        Route::post('/study/papers', [StudyController::class, 'markPaper'])->middleware('throttle:6,1');
        Route::get('/study/papers/{id}', [StudyController::class, 'showPaper'])->whereNumber('id')->middleware('throttle:120,1');
        Route::get('/study/cards', [StudyController::class, 'dueCards'])->middleware('throttle:120,1');
        Route::post('/study/cards/{id}/review', [StudyController::class, 'reviewCard'])->whereNumber('id')->middleware('throttle:240,1');
        Route::get('/study/plan', [StudyController::class, 'showPlan'])->middleware('throttle:120,1');
        Route::post('/study/plan', [StudyController::class, 'createPlan'])->middleware('throttle:6,1');
        Route::patch('/study/plan/days/{index}', [StudyController::class, 'markPlanDay'])->whereNumber('index')->middleware('throttle:120,1');
        Route::delete('/study/plan', [StudyController::class, 'deletePlan'])->middleware('throttle:30,1');
        Route::get('/study/profile', [StudySocialController::class, 'profile'])->middleware('throttle:120,1');
        Route::put('/study/profile', [StudySocialController::class, 'saveProfile'])->middleware('throttle:30,1');
        Route::get('/study/leaderboard', [StudySocialController::class, 'leaderboard'])->middleware('throttle:120,1');
        Route::post('/study/challenges', [StudySocialController::class, 'createChallenge'])->middleware('throttle:30,1');
        Route::get('/study/challenges/{code}', [StudySocialController::class, 'showChallenge'])->where('code', '[A-Za-z0-9]{4,12}')->middleware('throttle:120,1');
        Route::post('/study/challenges/{code}/join', [StudySocialController::class, 'joinChallenge'])->where('code', '[A-Za-z0-9]{4,12}')->middleware('throttle:20,1');
        Route::post('/study/parent-code', [StudySocialController::class, 'parentCode'])->middleware('throttle:10,1');
        Route::get('/study/guardians', [StudySocialController::class, 'guardians'])->middleware('throttle:60,1');
        Route::delete('/study/guardians/{id}', [StudySocialController::class, 'removeGuardian'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/study/children', [StudySocialController::class, 'children'])->middleware('throttle:60,1');
        Route::post('/study/children', [StudySocialController::class, 'addChild'])->middleware('throttle:10,1');
        Route::delete('/study/children/{id}', [StudySocialController::class, 'removeChild'])->whereNumber('id')->middleware('throttle:30,1');
        Route::post('/study/lectures', [StudyController::class, 'createLecture'])->middleware('throttle:4,1');
        Route::get('/dictation', [DictationController::class, 'show'])->middleware('throttle:60,1');
        Route::post('/dictation/transcribe', [DictationController::class, 'transcribe'])->middleware('throttle:90,1');
        Route::post('/dictation/polish', [DictationController::class, 'polish'])->middleware('throttle:20,1');
        Route::post('/dictation/learn', [DictationController::class, 'learn'])->middleware('throttle:30,1');
        Route::get('/study/bank', [StudyBankController::class, 'index'])->middleware('throttle:120,1');
        Route::get('/study/bank/{id}', [StudyBankController::class, 'show'])->whereNumber('id')->middleware('throttle:120,1');
        Route::get('/study/admin/bank', [StudyBankController::class, 'adminIndex'])->middleware('throttle:120,1');
        Route::post('/study/admin/bank', [StudyBankController::class, 'store'])->middleware('throttle:10,1');
        Route::get('/study/admin/bank/{id}', [StudyBankController::class, 'adminShow'])->whereNumber('id')->middleware('throttle:120,1');
        Route::patch('/study/admin/bank/{id}', [StudyBankController::class, 'update'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/study/admin/bank/{id}', [StudyBankController::class, 'destroy'])->whereNumber('id')->middleware('throttle:30,1');
        Route::get('/study/tutors', [StudyTutorController::class, 'index'])->middleware('throttle:120,1');
        Route::get('/study/tutors/me', [StudyTutorController::class, 'mine'])->middleware('throttle:120,1');
        Route::put('/study/tutors/me', [StudyTutorController::class, 'apply'])->middleware('throttle:10,1');
        Route::post('/study/tutors/{id}/bookings', [StudyTutorController::class, 'book'])->whereNumber('id')->middleware('throttle:10,1');
        Route::get('/study/bookings', [StudyTutorController::class, 'bookings'])->middleware('throttle:120,1');
        Route::patch('/study/bookings/{id}', [StudyTutorController::class, 'updateBooking'])->whereNumber('id')->middleware('throttle:60,1');
        Route::get('/study/admin/tutors', [StudyTutorController::class, 'adminIndex'])->middleware('throttle:120,1');
        Route::patch('/study/admin/tutors/{id}', [StudyTutorController::class, 'adminUpdate'])->whereNumber('id')->middleware('throttle:60,1');
        // «مساعد المحل»: shop facts, products, Q&A and auto-replies on WhatsApp/Messenger/Instagram.
        Route::get('/shop', [ShopController::class, 'show'])->middleware('throttle:120,1');
        Route::patch('/shop', [ShopController::class, 'update'])->middleware('throttle:60,1');
        Route::post('/shop/preview', [ShopController::class, 'preview'])->middleware('throttle:20,1');
        Route::post('/shop/{kind}', [ShopController::class, 'addItem'])->whereIn('kind', ['products', 'faqs'])->middleware('throttle:120,1');
        Route::patch('/shop/{kind}/{id}', [ShopController::class, 'updateItem'])->whereIn('kind', ['products', 'faqs'])->whereNumber('id')->middleware('throttle:120,1');
        Route::delete('/shop/{kind}/{id}', [ShopController::class, 'deleteItem'])->whereIn('kind', ['products', 'faqs'])->whereNumber('id')->middleware('throttle:120,1');
        Route::post('/shop/contacts/{channel}/{customer}/bot', [ShopController::class, 'bot'])->whereIn('channel', ['whatsapp', 'messenger', 'instagram'])->where('customer', '\d{3,40}')->middleware('throttle:60,1');
        Route::post('/whatsapp/number', [WhatsAppController::class, 'addNumber'])->middleware('throttle:5,10');
        Route::post('/whatsapp/number/verify', [WhatsAppController::class, 'verifyNumber'])->middleware('throttle:10,10');
        Route::get('/whatsapp/conversations', [WhatsAppController::class, 'conversations'])->middleware('throttle:120,1');
        Route::get('/whatsapp/conversations/{waId}', [WhatsAppController::class, 'messages'])->where('waId', '\d{6,20}')->middleware('throttle:120,1');
        Route::post('/whatsapp/conversations/{waId}/text', [WhatsAppController::class, 'text'])->where('waId', '\d{6,20}')->middleware('throttle:60,1');
        Route::post('/whatsapp/conversations/{waId}/template', [WhatsAppController::class, 'template'])->where('waId', '\d{6,20}')->middleware('throttle:30,1');
        Route::post('/whatsapp/conversations/{waId}/voice', [WhatsAppController::class, 'voice'])->where('waId', '\d{6,20}')->middleware('throttle:30,1');
        Route::get('/{channel}/conversations', [MetaInboxController::class, 'conversations'])->whereIn('channel', ['messenger', 'instagram'])->middleware('throttle:120,1');
        Route::get('/{channel}/conversations/{customer}', [MetaInboxController::class, 'messages'])->whereIn('channel', ['messenger', 'instagram'])->where('customer', '\d{3,40}')->middleware('throttle:120,1');
        Route::post('/{channel}/conversations/{customer}/text', [MetaInboxController::class, 'text'])->whereIn('channel', ['messenger', 'instagram'])->where('customer', '\d{3,40}')->middleware('throttle:60,1');
        Route::post('/{channel}/conversations/{customer}/suggest', [MetaInboxController::class, 'suggest'])->whereIn('channel', ['messenger', 'instagram'])->where('customer', '\d{3,40}')->middleware('throttle:30,1');
        Route::post('/whatsapp/conversations/{waId}/suggest', [WhatsAppController::class, 'suggest'])->where('waId', '\d{6,20}')->middleware('throttle:30,1');
        Route::post('/links/{app}', [LinkController::class, 'start'])->where('app', '[a-z]+')->middleware('throttle:10,1');
        Route::delete('/links/{app}', [LinkController::class, 'destroy'])->where('app', '[a-z]+')->middleware('throttle:10,1');
        Route::post('/links/quotes/{quote}/confirm', [LinkController::class, 'confirm'])->whereNumber('quote')->middleware('throttle:10,1');
        Route::get('/links/quotes/{quote}/order', [LinkController::class, 'track'])->whereNumber('quote')->middleware('throttle:30,1');
        Route::post('/links/quotes/{quote}/cancel', [LinkController::class, 'cancel'])->whereNumber('quote')->middleware('throttle:10,1');
        Route::post('/links/quotes/{quote}/requote', [LinkController::class, 'requote'])->whereNumber('quote')->middleware('throttle:20,1');
        Route::post('/links/quotes/{quote}/locate', [LinkController::class, 'locate'])->whereNumber('quote')->middleware('throttle:20,1');
        Route::post('/location/link', [LocationController::class, 'link'])->middleware('throttle:20,1');
        Route::get('/location', [LocationController::class, 'show'])->middleware('throttle:120,1');
        Route::post('/links/{app}/places', [LinkController::class, 'savePlace'])->where('app', '[a-z]+')->middleware('throttle:10,1');
        Route::get('/auth/me', [AuthController::class, 'me']);
        Route::post('/auth/logout', [AuthController::class, 'logout']);
        Route::get('/auth/sessions', [SessionsController::class, 'index']);
        Route::delete('/auth/sessions/{id}', [SessionsController::class, 'destroy'])->whereNumber('id');
        Route::post('/auth/sessions/others', [SessionsController::class, 'others']);
        Route::delete('/account', [AccountController::class, 'destroy'])->middleware('throttle:5,1');
        Route::get('/octopus', [OctopusController::class, 'show']);
        Route::put('/octopus', [OctopusController::class, 'update'])->middleware('throttle:30,1');
        Route::get('/training-consent', [TrainingConsentController::class, 'show']);
        Route::put('/training-consent', [TrainingConsentController::class, 'update'])->middleware('throttle:20,1');
        Route::get('/memory', [MemoryController::class, 'show']);
        Route::patch('/memory', [MemoryController::class, 'settings'])->middleware('throttle:30,1');
        Route::post('/memory/items', [MemoryController::class, 'store'])->middleware('throttle:60,1');
        Route::patch('/memory/items/{id}', [MemoryController::class, 'update'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/memory/items/{id}', [MemoryController::class, 'destroy'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/memory/items', [MemoryController::class, 'clear'])->middleware('throttle:10,1');
        Route::get('/conversations', [ConversationController::class, 'index']);
        Route::post('/conversations', [ConversationController::class, 'store']);
        Route::get('/conversations/{id}', [ConversationController::class, 'show'])->whereNumber('id');
        Route::patch('/conversations/{id}', [ConversationController::class, 'update'])->whereNumber('id')->middleware('throttle:60,1');
        Route::delete('/conversations/{id}', [ConversationController::class, 'destroy'])->whereNumber('id')->middleware('throttle:60,1');
        Route::post('/conversations/{id}/messages', [ConversationController::class, 'message'])->whereNumber('id')->middleware('throttle:30,1');
        Route::post('/conversations/{id}/messages/stream', [ConversationController::class, 'stream'])->whereNumber('id')->middleware('throttle:30,1');
        // «شارك الدردشة»: a link a friend opens and continues in their own account.
        Route::post('/conversations/{id}/share', [ChatShareController::class, 'store'])->whereNumber('id')->middleware('throttle:30,1');
        Route::delete('/conversations/{id}/share', [ChatShareController::class, 'destroy'])->whereNumber('id')->middleware('throttle:30,1');
        Route::post('/shared/{token}/continue', [ChatShareController::class, 'continue'])->where('token', '[A-Za-z0-9]{16,32}')->middleware('throttle:20,1');
        Route::post('/conversations/{id}/offline-sync', [ConversationController::class, 'offlineSync'])->whereNumber('id')->middleware('throttle:60,1');
        Route::get('/voice/config', [SpeechController::class, 'configuration'])->middleware('throttle:60,1');
        Route::get('/voice/greeting', [SpeechController::class, 'greeting'])->middleware('throttle:20,1');
        Route::get('/live/config', [LiveCallController::class, 'configuration'])->middleware('throttle:60,1');
        Route::post('/live/sessions', [LiveCallController::class, 'start'])->middleware('throttle:10,1');
        Route::post('/live/sessions/{session}/remember', [LiveCallController::class, 'remember'])->whereNumber('session')->middleware('throttle:30,1');
        Route::post('/live/sessions/{session}/tool', [LiveCallController::class, 'tool'])->whereNumber('session')->middleware('throttle:60,1');
        Route::post('/live/sessions/{session}/resume', [LiveCallController::class, 'resume'])->whereNumber('session')->middleware('throttle:10,1');
        Route::post('/live/sessions/{session}/end', [LiveCallController::class, 'end'])->whereNumber('session')->middleware('throttle:20,1');
        Route::get('/album', [PicturesController::class, 'album'])->middleware('throttle:30,1');
        Route::get('/games/snake', [PicturesController::class, 'board'])->middleware('throttle:60,1');
        Route::post('/games/snake', [PicturesController::class, 'score'])->middleware('throttle:20,1');
        Route::post('/conversations/{conversation}/messages/{message}/pictures/{picture}/{action}', [ConversationController::class, 'improvePicture'])
            ->whereNumber('conversation')->whereNumber('message')
            ->where(['picture' => '[a-z0-9]{40}\.(jpg|png|webp)', 'action' => 'hd|bg|more'])->middleware('throttle:20,1');
        Route::post('/conversations/{conversation}/messages/{message}/draw', [ConversationController::class, 'draw'])
            ->whereNumber('conversation')->whereNumber('message')->middleware('throttle:10,1');
        Route::get('/conversations/{conversation}/messages/{message}/image', [ConversationController::class, 'image'])
            ->whereNumber('conversation')->whereNumber('message')->middleware('throttle:120,1');
        Route::post('/conversations/{conversation}/messages/{message}/feedback', [MessageFeedbackController::class, 'store'])
            ->whereNumber('conversation')->whereNumber('message')->middleware('throttle:60,1');
        // App Store 1.2: report a reply or picture, report or block another student.
        Route::post('/conversations/{conversation}/messages/{message}/report', [SafetyController::class, 'reportMessage'])
            ->whereNumber('conversation')->whereNumber('message')->middleware('throttle:30,1');
        Route::post('/study/report', [SafetyController::class, 'reportPlayer'])->middleware('throttle:30,1');
        Route::get('/blocks', [SafetyController::class, 'blocks'])->middleware('throttle:60,1');
        Route::post('/blocks', [SafetyController::class, 'block'])->middleware('throttle:30,1');
        Route::delete('/blocks/{id}', [SafetyController::class, 'unblock'])->whereNumber('id')->middleware('throttle:30,1');
        Route::post('/conversations/{conversation}/messages/{message}/speech', [SpeechController::class, 'render'])
            ->whereNumber('conversation')->whereNumber('message')->middleware('throttle:40,1');
        Route::post('/conversations/{conversation}/speech/preview', [SpeechController::class, 'preview'])
            ->whereNumber('conversation')->middleware('throttle:40,1');
        Route::post('/conversations/{conversation}/messages/{message}/story/{part}', [SpeechController::class, 'storyPart'])
            ->whereNumber('conversation')->whereNumber('message')->whereNumber('part')->middleware('throttle:40,1');
    });
    Route::post('/demo/quotes', DemoQuoteController::class)->middleware('throttle:30,1');
    Route::post('/demo/invoices', [DemoInvoiceController::class, 'store'])->middleware('throttle:30,1');
    Route::get('/demo/invoices', [DemoInvoiceController::class, 'index'])->middleware('throttle:30,1');
});

// The hosted Moamalat checkout page and what it reports back. Every link is a short-lived signed
// URL minted by POST /v1/billing/card; nothing here grants a plan by itself.
Route::prefix('payments/moamalat')->group(function (): void {
    Route::get('/{payment}', [MoamalatCheckoutController::class, 'show'])->middleware('signed:relative')->name('payments.moamalat.page');
    Route::post('/{payment}/complete', [MoamalatCheckoutController::class, 'complete'])->middleware(['signed:relative', 'throttle:30,1'])->name('payments.moamalat.complete');
    Route::post('/{payment}/failed', [MoamalatCheckoutController::class, 'failed'])->middleware(['signed:relative', 'throttle:30,1'])->name('payments.moamalat.failed');
    Route::post('/{payment}/cancel', [MoamalatCheckoutController::class, 'cancel'])->middleware(['signed:relative', 'throttle:30,1'])->name('payments.moamalat.cancel');
});
