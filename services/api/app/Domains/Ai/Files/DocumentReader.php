<?php

namespace App\Domains\Ai\Files;

use Smalot\PdfParser\Parser;
use Throwable;
use ZipArchive;

/**
 * Reads the text of a file the person attached (PDF, Word, plain text, CSV), so any
 * model can answer about it. Scanned PDFs without text give nothing: the app suggests
 * sending a photo instead.
 */
final class DocumentReader
{
    /** Longest text handed to the model, in characters. */
    public const MAX_CHARS = 30000;

    public const TYPES = [
        'application/pdf' => 'pdf',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document' => 'docx',
        'application/zip' => 'docx',
        'text/plain' => 'txt',
        'text/csv' => 'txt',
        'text/markdown' => 'txt',
        'application/csv' => 'txt',
    ];

    /** @return array{text: string, truncated: bool}|null null when no text could be read */
    public function read(string $bytes, string $mime): ?array
    {
        $kind = self::TYPES[$mime] ?? null;
        try {
            $text = match ($kind) {
                'pdf' => (new Parser)->parseContent($bytes)->getText(),
                'docx' => $this->docx($bytes),
                'txt' => mb_check_encoding($bytes, 'UTF-8') ? $bytes : mb_convert_encoding($bytes, 'UTF-8', 'Windows-1256'),
                default => null,
            };
        } catch (Throwable) {
            return null;
        }
        if (! is_string($text)) {
            return null;
        }
        $text = trim(preg_replace("/[ \t]+/u", ' ', preg_replace("/\R{3,}/u", "\n\n", $text) ?? $text) ?? $text);
        if (mb_strlen($text) < 2) {
            return null;
        }

        return ['text' => mb_substr($text, 0, self::MAX_CHARS), 'truncated' => mb_strlen($text) > self::MAX_CHARS];
    }

    private function docx(string $bytes): ?string
    {
        $path = tempnam(sys_get_temp_dir(), 'cfdoc');
        file_put_contents($path, $bytes);
        try {
            $zip = new ZipArchive;
            if ($zip->open($path) !== true) {
                return null;
            }
            $xml = $zip->getFromName('word/document.xml');
            $zip->close();
            if (! is_string($xml)) {
                return null;
            }
            $xml = str_replace(['</w:p>', '<w:tab/>', '<w:br/>'], ["\n", "\t", "\n"], $xml);

            return html_entity_decode(strip_tags($xml), ENT_QUOTES | ENT_XML1, 'UTF-8');
        } finally {
            @unlink($path);
        }
    }
}
