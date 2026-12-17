<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Desktop\DesktopAgent;
use App\Domains\Plugins\Plugins;
use App\Http\Controllers\Controller;
use App\Models\Conversation;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** ChatFlex on Windows: check in, pick up jobs, ask what to do next, report back. */
class DesktopController extends Controller
{
    public function hello(Request $request, DesktopAgent $agent): JsonResponse
    {
        $data = $request->validate([
            'machine' => ['required', 'string', 'max:120'],
            'found' => ['nullable', 'array', 'max:20'],
            'found.*.name' => ['nullable', 'string', 'max:120'],
            'found.*.path' => ['nullable', 'string', 'max:400'],
            'found.*.data' => ['nullable', 'array', 'max:20'],
            'schema' => ['nullable', 'string', 'max:60000'],
        ]);

        return response()->json(['data' => ['jobs' => $agent->hello($request->user(), $data['machine'], $data['found'] ?? [], $data['schema'] ?? null)]]);
    }

    /** Fast path: answer a lookup straight from the program's database, no screen. */
    public function ask(Request $request, DesktopAgent $agent, int $id): JsonResponse
    {
        $data = $request->validate([
            'data' => ['nullable', 'string', 'max:20000'],
        ]);
        $job = $this->job($request, $id);

        return response()->json(['data' => $agent->ask($job, $data['data'] ?? null)]);
    }

    public function step(Request $request, DesktopAgent $agent, int $id): JsonResponse
    {
        $data = $request->validate([
            'title' => ['nullable', 'string', 'max:300'],
            'elements' => ['nullable', 'array', 'max:400'],
            'image' => ['nullable', 'string', 'max:5000000'],
            'note' => ['nullable', 'string', 'max:600'],
            'data' => ['nullable', 'string', 'max:20000'],
        ]);
        $job = $this->job($request, $id);

        return response()->json(['data' => $agent->step($job, $data)]);
    }

    public function finish(Request $request, Plugins $plugins, int $id): JsonResponse
    {
        $data = $request->validate([
            'ok' => ['required', 'boolean'],
            'summary' => ['nullable', 'string', 'max:2000'],
            'image' => ['nullable', 'string', 'max:5000000'],
            'sent' => ['nullable', 'string', 'max:200'],
        ]);
        $job = $this->job($request, $id);
        $summary = trim((string) ($data['summary'] ?? '')) ?: ($data['ok'] ? 'تمت.' : 'ما قدرتش نكملها.');
        $note = '';
        // Gmail goes from the server (the customer's own Google account); WhatsApp is sent by the computer.
        if ($data['ok'] && str_starts_with($job->deliver, 'gmail')) {
            $to = trim(substr($job->deliver, 6));
            $sent = $plugins->sendMail($request->user(), $to === '' ? 'me' : $to, 'من شات فلكس: '.mb_substr($job->goal, 0, 80), $summary, $data['image'] ?? null);
            $note = $sent === null ? "\n\n(ما قدرتش نبعتها على جيميل: اربط جوجل من الإضافات وعطيه إذن الإرسال.)" : "\n\n📧 انبعتت على جيميل ({$sent}).";
        } elseif (filled($data['sent'] ?? null)) {
            $note = "\n\n✅ ".$data['sent'];
        }
        DB::table('desktop_jobs')->where('id', $job->id)->update([
            'status' => $data['ok'] ? 'done' : 'failed', 'result' => mb_substr($summary.$note, 0, 4000), 'updated_at' => now(),
        ]);
        // Write it as a user/assistant pair: the chat reads messages two by two, so a lone
        // assistant message would be dropped and the result would never show.
        if ($job->conversation_id !== null && ($conversation = Conversation::find($job->conversation_id)) !== null) {
            $conversation->messages()->create(['role' => 'user', 'content' => '🖥️ '.mb_substr($job->goal, 0, 120)]);
            $conversation->messages()->create(['role' => 'assistant', 'content' => '🖥️ '.$summary.$note]);
            $conversation->touch();
        }

        return response()->json(['data' => ['ok' => true]]);
    }

    /** «وقّف»: stops whatever the computer is doing or about to do for this customer. */
    public function cancel(Request $request, DesktopAgent $agent): JsonResponse
    {
        $stopped = $agent->cancel($request->user());

        return response()->json(['data' => ['stopped' => $stopped]]);
    }

    private function job(Request $request, int $id): object
    {
        $job = DB::table('desktop_jobs')->where('id', $id)->where('user_id', $request->user()->id)->first();
        abort_if($job === null || $job->status !== 'running', 404);

        return $job;
    }
}
