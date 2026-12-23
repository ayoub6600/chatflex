<?php

namespace App\Domains\NanoLibo;

use App\Domains\Libo\PiiScrubber;
use Illuminate\Database\Query\Builder;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use RuntimeException;
use ZipArchive;

/** Packs the approved pictures for training: 00001.jpg + 00001.txt (its caption), and manifest.json. */
final class Dataset
{
    /** Exports hold customers' pictures, so they are deleted after use and when a customer withdraws. */
    public const FOLDER = 'nano-libo/exports';

    /**
     * @param  array<string, string>  $extra  more files for the zip: name inside => path on disk
     * @return array{path: string, count: int, ids: list<int>, manifest: array<string, mixed>}
     */
    public function export(array $extra = []): array
    {
        $disk = Storage::disk('local');
        $disk->makeDirectory(self::FOLDER);
        $path = self::FOLDER.'/nano-libo-'.now()->format('Ymd-His').'-'.Str::lower(Str::random(24)).'.zip';
        $zip = new ZipArchive;
        if ($zip->open($disk->path($path), ZipArchive::CREATE | ZipArchive::OVERWRITE) !== true) {
            throw new RuntimeException('The training zip could not be created.');
        }
        $maxCount = (int) config('chatflex.nano_libo.max_photos');
        $maxBytes = (int) config('chatflex.nano_libo.max_mb') * 1024 * 1024;
        $scrubber = new PiiScrubber;
        $seen = $ids = $files = [];
        $bytes = 0;
        $skipped = ['missing' => 0, 'duplicate' => 0, 'over_limit' => 0];
        // The owner's own photos come first: they are real, and worth more than drawn pictures.
        $rows = self::usable()
            ->orderByRaw("CASE WHEN s.source = 'owner_upload' THEN 0 ELSE 1 END")->orderByDesc('s.id')
            ->get(['s.id', 's.source', 's.path', 's.hash', 's.caption', 's.category']);
        foreach ($rows as $row) {
            if (! $disk->exists($row->path)) {
                $skipped['missing']++;

                continue;
            }
            $extension = strtolower(pathinfo($row->path, PATHINFO_EXTENSION));
            $hash = $row->hash ?? hash_file('sha256', $disk->path($row->path));
            if (isset($seen[$hash])) {
                $skipped['duplicate']++;

                continue;
            }
            $size = $disk->size($row->path);
            if (count($ids) >= $maxCount || $bytes + $size > $maxBytes) {
                $skipped['over_limit']++;

                continue;
            }
            $seen[$hash] = true;
            $bytes += $size;
            $ids[] = (int) $row->id;
            $name = sprintf('%05d', count($ids));
            $caption = $row->source === 'owner_upload' ? Samples::ownerCaption($row->category, (string) $row->caption) : $scrubber->scrub((string) $row->caption);
            $zip->addFile($disk->path($row->path), $name.'.'.$extension);
            // Pictures are already compressed.
            $zip->setCompressionName($name.'.'.$extension, ZipArchive::CM_STORE);
            $zip->addFromString($name.'.txt', $caption);
            $files[] = ['file' => $name.'.'.$extension, 'sha256' => $hash, 'source' => $row->source, 'category' => $row->category];
        }
        $manifest = [
            'created_at' => now()->toIso8601String(), 'count' => count($ids), 'bytes' => $bytes,
            'sources' => array_count_values(array_column($files, 'source')), 'categories' => array_count_values(array_column($files, 'category')),
            'skipped' => $skipped, 'files' => $files,
        ];
        $zip->addFromString('manifest.json', (string) json_encode($manifest, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES));
        foreach ($extra as $name => $file) {
            $zip->addFile($file, $name);
        }
        if (! $zip->close()) {
            throw new RuntimeException('The training zip could not be written.');
        }

        return ['path' => $path, 'count' => count($ids), 'ids' => $ids, 'manifest' => $manifest];
    }

    /**
     * What may be trained on: approved, and for a customer's picture still agreed to, and not rated 👎,
     * reported, or from an account that is suspended or now known to be under 18.
     */
    public static function usable(): Builder
    {
        return DB::table('nano_libo_samples as s')->leftJoin('users as u', 'u.id', '=', 's.user_id')->where('s.status', 'approved')
            ->where(fn ($q) => $q->where('s.source', 'owner_upload')->orWhere(fn ($c) => $c
                ->whereNotNull('u.train_consent_at')->whereNull('u.suspended_at')->where('s.rating', '>=', 0)
                ->whereNotIn('s.user_id', Samples::schoolAccounts('study_notes'))->whereNotIn('s.user_id', Samples::schoolAccounts('study_quizzes'))
                ->whereNotExists(fn ($report) => $report->from('content_reports as r')->whereColumn('r.message_id', 's.message_id')->where('r.status', '!=', 'dismissed'))));
    }
}
