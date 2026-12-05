<?php

namespace Tests\Unit;

use App\Domains\Libo\PiiScrubber;
use PHPUnit\Framework\TestCase;

class PiiScrubberTest extends TestCase
{
    public function test_it_masks_phones_emails_links_numbers_names_and_addresses(): void
    {
        $s = new PiiScrubber(['محمد الورفلي', 'Ali']);

        $this->assertSame('كلمني على [رقم_هاتف] يا [اسم]', $s->scrub('كلمني على 0912345678 يا محمد'));
        $this->assertSame('رقمي [رقم_هاتف]', $s->scrub('رقمي +218 92 345 6789'));
        $this->assertSame('رقمي [رقم_هاتف]', $s->scrub('رقمي ٠٩٤٥٦٧٨٩١٢'));
        $this->assertSame('ابعتلي على [ايميل] ولا [رابط]', $s->scrub('ابعتلي على a.b@gmail.com ولا https://x.ly/abc'));
        $this->assertSame('البطاقة [رقم]', $s->scrub('البطاقة 4111 1111 1111 1111'));
        $this->assertSame('عنواني [عنوان]، تعال بدري', $s->scrub('عنواني قرجي قدام الجامع، تعال بدري'));
        $this->assertSame('[اسم] قال باهي', $s->scrub('ali قال باهي'));
        // Ordinary words that merely contain a name part are kept.
        $this->assertSame('عليك السلام، 15 دينار', $s->scrub('عليك السلام، 15 دينار'));
    }

    public function test_placeholder_only_text_is_useless(): void
    {
        $s = new PiiScrubber;
        $this->assertTrue($s->isUseless($s->scrub('0912345678')));
        $this->assertFalse($s->isUseless($s->scrub('نبي نحجز تاكسي')));
    }
}
