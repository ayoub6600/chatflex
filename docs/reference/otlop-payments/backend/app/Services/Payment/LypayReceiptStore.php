<?php

namespace App\Services\Payment;

use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use InvalidArgumentException;

/**
 * The LYPay transfer screenshot, kept on the PRIVATE disk (storage/app/private, never web-served) and handed to admins only
 * through the admin API. Ported from Taxista's ChatImageService::store: a JPEG/PNG/WEBP is decoded and written again as a JPEG
 * no larger than MAX_SIDE, which drops whatever the file carried besides the picture (EXIF, the place it was taken) and
 * anything that is not really an image. GD cannot decode HEIC, so an iPhone HEIC is checked by its file signature and kept
 * as sent (served as image/heic).
 */
class LypayReceiptStore
{
    public const DISK = 'private';
    public const DIR = 'lypay-receipts';
    public const MAX_BYTES = 10 * 1024 * 1024;
    // a bank screenshot must stay readable (small digits): larger than a chat photo
    private const MAX_SIDE = 2000;
    private const HEIC_BRANDS = ['heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1', 'heif'];

    /**
     * @return array{path: string, mime: string, hash: string} hash = sha256 of the bytes the customer sent
     * @throws InvalidArgumentException when the file is not an acceptable image
     */
    public function store(UploadedFile $file): array
    {
        if (! $file->isValid() || (int) $file->getSize() <= 0 || (int) $file->getSize() > self::MAX_BYTES) {
            throw new InvalidArgumentException('size');
        }
        $bytes = (string) file_get_contents($file->getRealPath());
        if ($bytes === '' || strlen($bytes) > self::MAX_BYTES) {
            throw new InvalidArgumentException('size');
        }
        $hash = hash('sha256', $bytes);
        $base = self::DIR.'/'.now()->format('Y/m').'/'.Str::uuid();

        if ($this->isHeic($bytes)) {
            $path = $base.'.heic';
            Storage::disk(self::DISK)->put($path, $bytes);

            return ['path' => $path, 'mime' => 'image/heic', 'hash' => $hash];
        }

        $info = @getimagesizefromstring($bytes);
        if (! $info || ! in_array($info[2], [IMAGETYPE_JPEG, IMAGETYPE_PNG, IMAGETYPE_WEBP], true)) {
            throw new InvalidArgumentException('type');
        }
        $src = @imagecreatefromstring($bytes);
        if (! $src) {
            throw new InvalidArgumentException('type');
        }
        [$w, $h] = [imagesx($src), imagesy($src)];
        $scale = min(1, self::MAX_SIDE / max($w, $h));
        $nw = max(1, (int) round($w * $scale));
        $nh = max(1, (int) round($h * $scale));
        $out = imagecreatetruecolor($nw, $nh);
        // transparent PNG/WEBP areas become white, not black
        imagefill($out, 0, 0, imagecolorallocate($out, 255, 255, 255));
        imagecopyresampled($out, $src, 0, 0, 0, 0, $nw, $nh, $w, $h);
        ob_start();
        imagejpeg($out, null, 85);
        $jpeg = (string) ob_get_clean();
        imagedestroy($src);
        imagedestroy($out);

        $path = $base.'.jpg';
        Storage::disk(self::DISK)->put($path, $jpeg);

        return ['path' => $path, 'mime' => 'image/jpeg', 'hash' => $hash];
    }

    public function exists(string $path): bool
    {
        return $path !== '' && Storage::disk(self::DISK)->exists($path);
    }

    public function get(string $path): string
    {
        return (string) Storage::disk(self::DISK)->get($path);
    }

    public function delete(string $path): void
    {
        Storage::disk(self::DISK)->delete($path);
    }

    /** ISO-BMFF "ftyp" box with a HEIF/HEIC brand (major or compatible). */
    private function isHeic(string $bytes): bool
    {
        if (strlen($bytes) < 16 || substr($bytes, 4, 4) !== 'ftyp') {
            return false;
        }
        $size = unpack('N', substr($bytes, 0, 4))[1];
        $size = max(16, min($size, 64, strlen($bytes)));
        $brands = [substr($bytes, 8, 4)];
        for ($i = 16; $i + 4 <= $size; $i += 4) {
            $brands[] = substr($bytes, $i, 4);
        }

        return array_intersect($brands, self::HEIC_BRANDS) !== [];
    }
}
