<?php

namespace App\Http\Controllers\Console;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Symfony\Component\HttpFoundation\Response;

/**
 * «صور نانو ليبو»: the owner uploads Libyan pictures from the phone to train the picture model.
 * Files stay private under storage/app/nano-libo/<category>/ and are only shown in the console.
 */
class NanoLiboController extends ConsoleController
{
    public const CATEGORIES = ['food', 'places', 'clothing', 'ads'];

    /** 'mine' = the owner took it; 'agreed' = whoever took it, or is in it, agreed. */
    public const CONSENT = ['mine', 'agreed'];

    public function index(Request $request): JsonResponse
    {
        $category = in_array($request->query('category'), self::CATEGORIES, true) ? $request->query('category') : null;
        $counts = DB::table('nano_libo_photos')->selectRaw('category, COUNT(*) AS total')->groupBy('category')->pluck('total', 'category');
        $recent = DB::table('nano_libo_photos')->when($category, fn ($q) => $q->where('category', $category))
            ->orderByDesc('id')->limit(60)->get(['id', 'category', 'consent', 'note', 'created_at']);

        return $this->json(['data' => [
            'counts' => collect(self::CATEGORIES)->mapWithKeys(fn ($c) => [$c => (int) ($counts[$c] ?? 0)])->all(),
            'total' => (int) $counts->sum(),
            // Enough for a first training run; 1,500+ is the real goal.
            'first_goal' => 300,
            'recent' => $recent->map(fn ($row) => [
                'id' => (int) $row->id, 'category' => $row->category, 'consent' => $row->consent, 'note' => $row->note, 'created_at' => $row->created_at,
            ])->all(),
        ]]);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate([
            'category' => ['required', 'in:'.implode(',', self::CATEGORIES)],
            'consent' => ['required', 'in:'.implode(',', self::CONSENT)],
            'note' => ['nullable', 'string', 'max:200'],
            'photo' => ['required', 'file', 'max:20480', 'mimes:jpg,jpeg,png,webp,heic,heif'],
        ]);
        $file = $request->file('photo');
        $extension = strtolower($file->guessExtension() ?: $file->getClientOriginalExtension() ?: 'jpg');
        $path = 'nano-libo/'.$data['category'].'/'.Str::lower(Str::random(32)).'.'.$extension;
        Storage::disk('local')->put($path, (string) file_get_contents($file->getRealPath()));
        $id = DB::transaction(function () use ($data, $path): int {
            $id = DB::table('nano_libo_photos')->insertGetId([
                'category' => $data['category'], 'path' => $path, 'consent' => $data['consent'],
                'note' => $data['note'] ?? null, 'uploaded_by' => Auth::guard('web')->id(), 'created_at' => now(),
            ]);
            // The owner chose this picture, so it is approved for training already.
            DB::table('nano_libo_samples')->insert([
                'source' => 'owner_upload', 'photo_id' => $id, 'path' => $path, 'hash' => hash_file('sha256', Storage::disk('local')->path($path)),
                'caption' => $data['note'] ?? '', 'category' => $data['category'], 'status' => 'approved', 'created_at' => now(), 'updated_at' => now(),
            ]);

            return $id;
        });

        return $this->json(['data' => ['id' => $id]], 201);
    }

    public function photo(int $id): Response
    {
        $path = DB::table('nano_libo_photos')->where('id', $id)->value('path');
        abort_unless(is_string($path) && Storage::disk('local')->exists($path), 404);

        return Storage::disk('local')->response($path, null, ['Cache-Control' => 'private, max-age=86400', 'X-Content-Type-Options' => 'nosniff']);
    }

    public function destroy(int $id): JsonResponse
    {
        $path = DB::table('nano_libo_photos')->where('id', $id)->value('path');
        abort_unless(is_string($path), 404);
        Storage::disk('local')->delete($path);
        DB::table('nano_libo_samples')->where('photo_id', $id)->delete();
        DB::table('nano_libo_photos')->where('id', $id)->delete();
        $this->audit('nano_libo.photo.deleted', ['id' => $id]);

        return $this->json(['data' => ['deleted' => true]]);
    }
}
