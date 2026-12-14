<?php

namespace App\Domains\Ai\Files;

use Mpdf\Mpdf;
use PhpOffice\PhpPresentation\DocumentLayout;
use PhpOffice\PhpPresentation\IOFactory as PresentationIO;
use PhpOffice\PhpPresentation\PhpPresentation;
use PhpOffice\PhpPresentation\Style\Alignment;
use PhpOffice\PhpPresentation\Style\Bullet;
use PhpOffice\PhpPresentation\Style\Color;
use PhpOffice\PhpPresentation\Style\Fill;
use PhpOffice\PhpSpreadsheet\Cell\Coordinate;
use PhpOffice\PhpSpreadsheet\Cell\DataType;
use PhpOffice\PhpSpreadsheet\Spreadsheet;
use PhpOffice\PhpSpreadsheet\Writer\Xlsx;
use PhpOffice\PhpWord\Element\Table;
use PhpOffice\PhpWord\IOFactory as WordIO;
use PhpOffice\PhpWord\PhpWord;
use PhpOffice\PhpWord\Shared\Html;

/**
 * Turns what the model wrote into the file itself: HTML for PDF, Word and pages,
 * JSON for PowerPoint slides and Excel sheets. Arabic text is laid out right to left.
 */
final class FileBuilder
{
    /** @return string|null the file's bytes, or null when the content could not make a file */
    public function build(string $kind, string $title, string $content): ?string
    {
        return match ($kind) {
            'html' => $this->page($title, $content),
            'pdf' => $this->pdf($title, $content),
            'docx' => $this->word($title, $content),
            'pptx' => $this->slides($title, $content),
            'xlsx' => $this->sheets($content),
            default => null,
        };
    }

    public static function arabic(string $text): bool
    {
        $letters = preg_match_all('/\p{L}/u', strip_tags($text));
        $arabic = preg_match_all('/\p{Arabic}/u', strip_tags($text));

        return $letters > 0 && $arabic / $letters > .3;
    }

    private function page(string $title, string $html): ?string
    {
        if (stripos($html, '<') === false) {
            return null;
        }
        if (stripos($html, '<html') === false) {
            $direction = self::arabic($html) ? 'rtl' : 'ltr';
            $html = '<!DOCTYPE html><html lang="ar" dir="'.$direction.'"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
                .'<title>'.e($title).'</title></head><body>'.$html.'</body></html>';
        }

        return $html;
    }

    private function pdf(string $title, string $html): ?string
    {
        $body = $this->body($html);
        if (trim(strip_tags($body)) === '') {
            return null;
        }
        $directory = storage_path('app/mpdf');
        if (! is_dir($directory)) {
            mkdir($directory, 0775, true);
        }
        $rtl = self::arabic($body);
        $pdf = new Mpdf([
            'mode' => 'utf-8', 'format' => 'A4', 'tempDir' => $directory, 'default_font' => 'dejavusans',
            'margin_top' => 18, 'margin_bottom' => 18, 'margin_left' => 16, 'margin_right' => 16,
        ]);
        $pdf->autoScriptToLang = true;
        $pdf->autoLangToFont = true;
        $pdf->SetDirectionality($rtl ? 'rtl' : 'ltr');
        $pdf->SetTitle($title);
        $pdf->SetCreator('ChatFlex');
        $pdf->SetFooter('ChatFlex||{PAGENO} / {nbpg}');
        $pdf->WriteHTML('<style>body{font-size:11.5pt;line-height:1.7;color:#1f2430}h1{color:#e8590c;font-size:21pt}h2{color:#333;font-size:15pt;border-bottom:1px solid #eee;padding-bottom:3px}'
            .'table{border-collapse:collapse;width:100%}th{background:#fff1e6}th,td{border:1px solid #ddd;padding:6px}</style>'.$this->styles($html).$body);

        return $pdf->Output('', 'S');
    }

    private function word(string $title, string $html): ?string
    {
        $body = $this->body($html);
        if (trim(strip_tags($body)) === '') {
            return null;
        }
        $rtl = self::arabic($body);
        $word = new PhpWord;
        $word->setDefaultFontName('Arial');
        $word->setDefaultFontSize(12);
        $word->getDocInfo()->setTitle($title)->setCreator('ChatFlex');
        $word->setDefaultParagraphStyle(['bidi' => $rtl, 'spaceAfter' => 120, 'alignment' => 'start']);
        foreach ([1 => 20, 2 => 16, 3 => 13] as $level => $size) {
            $word->addTitleStyle($level, ['size' => $size, 'bold' => true, 'color' => $level === 1 ? 'E8590C' : '222222', 'rtl' => $rtl], ['bidi' => $rtl, 'spaceAfter' => 160, 'alignment' => 'start']);
        }
        $section = $word->addSection();
        // Word's own parser is strict: only simple tags, closed, without attributes it does not know.
        $clean = (string) preg_replace('/\s(class|style|id)="[^"]*"/i', '', strip_tags($body, '<h1><h2><h3><h4><p><ul><ol><li><table><thead><tbody><tr><th><td><strong><b><em><i><u><br>'));
        $clean = str_replace(['<br>', '&nbsp;', '<table>'], ['<br/>', ' ', '<table style="width: 100%; border: 1px #BBBBBB solid;">'], $clean);
        Html::addHtml($section, $rtl ? (string) preg_replace('/<(p|li|td|th)>/i', '<$1 dir="rtl">', $clean) : $clean, false, false);
        foreach ($section->getElements() as $element) {
            if ($rtl && $element instanceof Table && $element->getStyle() instanceof \PhpOffice\PhpWord\Style\Table) {
                $element->getStyle()->setBidiVisual(true);
            }
        }
        $path = tempnam(sys_get_temp_dir(), 'docx');
        WordIO::createWriter($word, 'Word2007')->save($path);
        $bytes = (string) file_get_contents($path);
        @unlink($path);

        return $bytes;
    }

    private function slides(string $title, string $json): ?string
    {
        $data = $this->json($json);
        $slides = array_values(array_filter((array) ($data['slides'] ?? []), 'is_array'));
        if ($slides === []) {
            return null;
        }
        $rtl = self::arabic($json);
        $theme = preg_match('/^#?([0-9a-f]{6})$/i', (string) ($data['theme'] ?? ''), $m) === 1 ? strtoupper($m[1]) : 'E8590C';
        $deck = new PhpPresentation;
        $deck->getLayout()->setDocumentLayout(DocumentLayout::LAYOUT_SCREEN_16X9);
        $deck->getDocumentProperties()->setTitle($title)->setCreator('ChatFlex');
        $width = (int) $deck->getLayout()->getCX(DocumentLayout::UNIT_PIXEL);
        $height = (int) $deck->getLayout()->getCY(DocumentLayout::UNIT_PIXEL);
        $align = $rtl ? Alignment::HORIZONTAL_RIGHT : Alignment::HORIZONTAL_LEFT;

        $cover = $deck->getActiveSlide();
        $this->fill($cover->createRichTextShape()->setWidth($width)->setHeight($height)->setOffsetX(0)->setOffsetY(0), $theme);
        $this->text($cover, $title, 40, 'FFFFFF', true, [60, (int) ($height * .32), $width - 120, 120], Alignment::HORIZONTAL_CENTER, $rtl);
        $this->text($cover, (string) ($data['subtitle'] ?? ''), 20, 'FFF4EC', false, [60, (int) ($height * .32) + 130, $width - 120, 80], Alignment::HORIZONTAL_CENTER, $rtl);

        foreach (array_slice($slides, 0, 30) as $index => $item) {
            $slide = $deck->createSlide();
            $this->fill($slide->createRichTextShape()->setWidth($width)->setHeight(12)->setOffsetX(0)->setOffsetY(0), $theme);
            $this->text($slide, (string) ($item['title'] ?? ''), 30, $theme, true, [50, 40, $width - 100, 80], $align, $rtl);
            $body = $slide->createRichTextShape()->setWidth($width - 100)->setHeight($height - 190)->setOffsetX(50)->setOffsetY(140);
            $first = true;
            foreach (array_slice(array_values(array_filter((array) ($item['points'] ?? []), 'is_string')), 0, 8) as $point) {
                $paragraph = $first ? $body->getActiveParagraph() : $body->createParagraph();
                $first = false;
                $paragraph->getAlignment()->setHorizontal($align)->setIsRTL($rtl)->setMarginRight($rtl ? 30 : 0)->setMarginLeft($rtl ? 0 : 30)->setIndent(-20);
                $paragraph->getBulletStyle()->setBulletType(Bullet::TYPE_BULLET)->setBulletChar('•')->setBulletColor(new Color('FF'.$theme));
                $paragraph->setSpacingAfter(14);
                $run = $paragraph->createTextRun($point);
                $run->getFont()->setSize(20)->setColor(new Color('FF333333'))->setName('Arial');
            }
            $this->text($slide, (string) ($index + 2), 12, '999999', false, [$width - 90, $height - 45, 60, 30], Alignment::HORIZONTAL_CENTER, false);
            if (is_string($item['notes'] ?? null) && $item['notes'] !== '') {
                $slide->getNote()->createRichTextShape()->createTextRun($item['notes']);
            }
        }
        $path = tempnam(sys_get_temp_dir(), 'pptx');
        PresentationIO::createWriter($deck, 'PowerPoint2007')->save($path);
        $bytes = (string) file_get_contents($path);
        @unlink($path);

        return $bytes;
    }

    /** @param  array{0: int, 1: int, 2: int, 3: int}  $box  x, y, width, height */
    private function text(object $slide, string $words, int $size, string $color, bool $bold, array $box, string $align, bool $rtl): void
    {
        if (trim($words) === '') {
            return;
        }
        $shape = $slide->createRichTextShape()->setOffsetX($box[0])->setOffsetY($box[1])->setWidth($box[2])->setHeight($box[3]);
        $shape->getActiveParagraph()->getAlignment()->setHorizontal($align)->setIsRTL($rtl);
        $run = $shape->createTextRun($words);
        $run->getFont()->setSize($size)->setBold($bold)->setColor(new Color('FF'.$color))->setName('Arial');
    }

    private function fill(object $shape, string $color): void
    {
        $shape->getFill()->setFillType(Fill::FILL_SOLID)->setStartColor(new Color('FF'.$color))->setEndColor(new Color('FF'.$color));
    }

    private function sheets(string $json): ?string
    {
        $data = $this->json($json);
        $sheets = array_values(array_filter((array) ($data['sheets'] ?? []), fn ($s) => is_array($s) && is_array($s['rows'] ?? null) && $s['rows'] !== []));
        if ($sheets === []) {
            return null;
        }
        $book = new Spreadsheet;
        $book->getProperties()->setCreator('ChatFlex');
        foreach (array_slice($sheets, 0, 10) as $index => $sheet) {
            $page = $index === 0 ? $book->getActiveSheet() : $book->createSheet();
            $name = trim((string) preg_replace('/[\\\\\/?*\[\]:]/u', ' ', (string) ($sheet['name'] ?? '')));
            $page->setTitle(mb_substr($name === '' ? 'ورقة '.($index + 1) : $name, 0, 31));
            $page->setRightToLeft(self::arabic((string) json_encode($sheet, JSON_UNESCAPED_UNICODE)));
            $rows = array_values(array_filter(array_slice($sheet['rows'], 0, 2000), 'is_array'));
            $columns = 1;
            foreach ($rows as $r => $row) {
                $row = array_values(array_slice($row, 0, 50));
                $columns = max($columns, count($row));
                foreach ($row as $c => $value) {
                    $cell = [$c + 1, $r + 1];
                    if (is_int($value) || is_float($value)) {
                        $page->setCellValue($cell, $value);
                    } elseif (is_string($value) && str_starts_with($value, '=')) {
                        $page->setCellValue($cell, $value);
                    } else {
                        $page->setCellValueExplicit($cell, is_scalar($value) ? (string) $value : '', DataType::TYPE_STRING);
                    }
                }
            }
            $last = Coordinate::stringFromColumnIndex($columns);
            $page->getStyle('A1:'.$last.'1')->applyFromArray([
                'font' => ['bold' => true, 'color' => ['argb' => 'FFFFFFFF']],
                'fill' => ['fillType' => 'solid', 'startColor' => ['argb' => 'FFE8590C']],
            ]);
            $page->freezePane('A2');
            for ($c = 1; $c <= $columns; $c++) {
                $page->getColumnDimensionByColumn($c)->setAutoSize(true);
            }
        }
        $book->setActiveSheetIndex(0);
        $path = tempnam(sys_get_temp_dir(), 'xlsx');
        $writer = new Xlsx($book);
        // Excel works the formulas out when the file opens; a wrong one must not break the file here.
        $writer->setPreCalculateFormulas(false);
        $writer->save($path);
        $bytes = (string) file_get_contents($path);
        @unlink($path);

        return $bytes;
    }

    /** @return array<string, mixed> */
    private function json(string $text): array
    {
        $start = strpos($text, '{');
        $end = strrpos($text, '}');
        if ($start === false || $end === false) {
            return [];
        }
        $data = json_decode(substr($text, $start, $end - $start + 1), true);

        return is_array($data) ? $data : [];
    }

    /** The inside of <body>, without scripts. */
    private function body(string $html): string
    {
        if (preg_match('/<body[^>]*>(.*)(<\/body>|$)/is', $html, $match) === 1) {
            $html = $match[1];
        }
        $html = (string) preg_replace('/<(script|style|head)\b[^>]*>.*?<\/\1>/is', '', $html);

        return trim(str_contains($html, '<') ? $html : '<p>'.nl2br(e($html)).'</p>');
    }

    /** The model's own <style> blocks, for the PDF. */
    private function styles(string $html): string
    {
        preg_match_all('/<style\b[^>]*>.*?<\/style>/is', $html, $matches);

        return implode('', $matches[0]);
    }
}
