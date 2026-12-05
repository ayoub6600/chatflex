<?php

namespace Tests\Unit;

use App\Domains\Teaching\DialectTeacher;
use App\Domains\Teaching\LibyanDialect;
use PHPUnit\Framework\TestCase;

class LibyanDialectTest extends TestCase
{
    public function test_non_libyan_words_are_swapped_whole_words_only(): void
    {
        $this->assertSame('كيف حالك؟ الجو هلبة حلو توّا، باهي.', LibyanDialect::fix('كيفك؟ الجو برشا حلو دلوقتي، حسنًا.'));
        $this->assertSame('أكيد نعاونك هكي', LibyanDialect::fix('بالتأكيد نعاونك كده'));
        // Part of a longer word, English, and Libyan text stay as they are.
        $this->assertSame('كدهون Hello باهي توّا', LibyanDialect::fix('كدهون Hello باهي توّا'));
    }

    public function test_every_reply_gets_the_guide_and_the_fix(): void
    {
        $teacher = new DialectTeacher;
        $this->assertStringContainsString('بالفصحى ولا كلمة', $teacher->instructions([]));
        $this->assertSame('باهي، توّا نشوفلك', $teacher->interpret('حسنا، دلوقتي نشوفلك')['text']);
        $this->assertSame(DialectTeacher::HOLDING_REPLY, $teacher->interpret(DialectTeacher::ESCALATE_MARKER.' مش فاهم')['text']);
    }
}
