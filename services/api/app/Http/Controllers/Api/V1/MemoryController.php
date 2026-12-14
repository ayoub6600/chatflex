<?php

namespace App\Http\Controllers\Api\V1;

use App\Domains\Memory\PersonalMemory;
use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** «ذاكرتي»: the customer turns long memory on or off and sees, edits or deletes what the octopus knows. */
class MemoryController extends Controller
{
    public function __construct(private readonly PersonalMemory $memory) {}

    public function show(Request $request): JsonResponse
    {
        return $this->state($request->user());
    }

    public function settings(Request $request): JsonResponse
    {
        $data = $request->validate(['enabled' => ['required', 'boolean']]);
        $request->user()->forceFill(['memory_enabled' => $data['enabled']])->save();

        return $this->state($request->user());
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate(['content' => ['required', 'string', 'max:'.PersonalMemory::MAX_LENGTH]]);
        $id = $this->memory->add($request->user()->id, $data['content']);

        return $this->state($request->user(), $id === null ? 200 : 201);
    }

    public function update(Request $request, int $id): JsonResponse
    {
        $data = $request->validate(['content' => ['required', 'string', 'max:'.PersonalMemory::MAX_LENGTH]]);
        abort_unless($this->memory->update($request->user()->id, $id, $data['content']), 404);

        return $this->state($request->user());
    }

    public function destroy(Request $request, int $id): JsonResponse
    {
        abort_unless($this->memory->delete($request->user()->id, $id), 404);

        return $this->state($request->user());
    }

    public function clear(Request $request): JsonResponse
    {
        $this->memory->clear($request->user()->id);

        return $this->state($request->user());
    }

    private function state(User $user, int $status = 200): JsonResponse
    {
        return response()->json(['data' => ['enabled' => $this->memory->enabled($user), 'items' => $this->memory->items($user->id),
            'opener' => $this->memory->opener($user), 'max_items' => PersonalMemory::MAX_ITEMS]], $status)->header('Cache-Control', 'no-store');
    }
}
