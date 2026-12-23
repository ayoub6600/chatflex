<?php

namespace App\Domains\NanoLibo;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Storage;
use ZipArchive;

/**
 * Builds the training set from the pictures the owner approved: one zip in the Hugging Face
 * «imagefolder» shape (train/<sha>.<ext> + train/metadata.jsonl) and a manifest.json beside it.
 * Exact copies (same bytes) and near copies (same tiny fingerprint) are only taken once.
 */
final class DatasetExport
{
    public function __construct(private readonly TrainingSamples $samples) {}

    /**
     * @param  bool  $all  every approved picture, not only the ones no version was trained on yet
     * @return array{zip: string, manifest: string, count: int, skipped: int, sample_ids: list<int>}
     */
    public function build(string $folder, bool $all = false): array
    {
        $this->samples->sweep();
        File::ensureDirectoryExists($folder);
        $zipPath = rtrim($folder, '/').'/dataset.zip';
        $zip = new ZipArchive;
        $zip->open($zipPath, ZipArchive::CREATE | ZipArchive::OVERWRITE);
        $seen = [];
        $prints = [];
        $rows = [];
        $ids = [];
        $skipped = 0;
        $query = DB::table('nano_libo_samples')->where('status', 'approved')->orderBy('id');
        if (! $all) {
            $query->whereNull('version_id');
        }
        foreach ($query->get(['id', 'path', 'sha256', 'caption', 'provider']) as $sample) {
            $bytes = Storage::disk('local')->exists($sample->path) ? (string) Storage::disk('local')->get($sample->path) : '';
            $print = $bytes === '' ? null : self::fingerprint($bytes);
            if ($bytes === '' || trim((string) $sample->caption) === '' || isset($seen[$sample->sha256]) || ($print !== null && isset($prints[$print]))) {
                $skipped++;

                continue;
            }
            $seen[$sample->sha256] = true;
            if ($print !== null) {
                $prints[$print] = true;
            }
            $name = $sample->sha256.'.'.pathinfo($sample->path, PATHINFO_EXTENSION);
            $zip->addFromString('train/'.$name, $bytes);
            // No customer, message or account detail leaves the server: only the picture, its caption and where it was drawn.
            $rows[] = ['file_name' => $name, 'text' => $sample->caption, 'sha256' => $sample->sha256, 'provider' => $sample->provider];
            $ids[] = (int) $sample->id;
        }
        $metadata = implode("\n", array_map(fn (array $row) => json_encode(['file_name' => $row['file_name'], 'text' => $row['text']], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), $rows));
        $zip->addFromString('train/metadata.jsonl', $metadata === '' ? '' : $metadata."\n");
        $manifest = [
            'exported_at' => now()->toIso8601String(), 'count' => count($rows), 'skipped_duplicates_or_missing' => $skipped,
            'all' => $all, 'sample_ids' => $ids, 'files' => $rows,
        ];
        $json = (string) json_encode($manifest, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        $zip->addFromString('manifest.json', $json);
        $zip->close();
        $manifestPath = rtrim($folder, '/').'/manifest.json';
        File::put($manifestPath, $json);

        return ['zip' => $zipPath, 'manifest' => $manifestPath, 'count' => count($rows), 'skipped' => $skipped, 'sample_ids' => $ids];
    }

    /** An 8x8 brightness fingerprint: the same picture saved twice, or resized, gives the same one. */
    public static function fingerprint(string $bytes): ?string
    {
        if (! function_exists('imagecreatefromstring')) {
            return null;
        }
        $picture = @imagecreatefromstring($bytes);
        if ($picture === false) {
            return null;
        }
        $small = imagecreatetruecolor(8, 8);
        imagecopyresampled($small, $picture, 0, 0, 0, 0, 8, 8, imagesx($picture), imagesy($picture));
        $levels = [];
        for ($y = 0; $y < 8; $y++) {
            for ($x = 0; $x < 8; $x++) {
                $colour = imagecolorat($small, $x, $y);
                $levels[] = (($colour >> 16) & 0xFF) * 0.299 + (($colour >> 8) & 0xFF) * 0.587 + ($colour & 0xFF) * 0.114;
            }
        }
        $average = array_sum($levels) / 64;

        return implode('', array_map(fn (float $level) => $level > $average ? '1' : '0', $levels));
    }
}
