import unittest

from export_app_text import Scrubber, build_dialogs


class ScrubberTest(unittest.TestCase):
    def test_masks_personal_data(self):
        s = Scrubber(["محمد الورفلي", "Ali"])
        self.assertEqual(s.scrub("كلمني على 0912345678 يا محمد"), "كلمني على [رقم_هاتف] يا [اسم]")
        self.assertEqual(s.scrub("رقمي ٠٩٤٥٦٧٨٩١٢"), "رقمي [رقم_هاتف]")
        self.assertEqual(s.scrub("رقمي +218 92 345 6789"), "رقمي [رقم_هاتف]")
        self.assertEqual(s.scrub("البطاقة 4111 1111 1111 1111"), "البطاقة [رقم]")
        self.assertEqual(s.scrub("عنواني قرجي قدام الجامع، تعال بدري"), "عنواني [عنوان]، تعال بدري")
        self.assertEqual(s.scrub("عليك السلام، 15 دينار"), "عليك السلام، 15 دينار")
        self.assertTrue(s.useless(s.scrub("0912345678")))


class DialogTest(unittest.TestCase):
    def test_merges_turns_and_labels_speakers(self):
        raw = [
            (1, "customer", "وين راك"), (1, "customer", "نستنا فيك"), (1, "driver", "توا نوصل، دقيقتين"),
            (2, 7, "السيارة لازالت موجودة؟"), (2, 9, "ايه موجودة"), (2, 7, "0912345678"),
            (3, "customer", "سلام"),
        ]
        out = list(build_dialogs(raw, Scrubber()))
        self.assertEqual(out[0], [{"speaker": "customer", "text": "وين راك\nنستنا فيك"}, {"speaker": "driver", "text": "توا نوصل، دقيقتين"}])
        self.assertEqual([t["speaker"] for t in out[1]], ["a", "b"])
        self.assertEqual(len(out), 2)

    def test_live_room_labels_many_speakers(self):
        raw = [(5, uid, "صباح الخير يا شباب") for uid in range(30)]
        labels = [t["speaker"] for t in next(build_dialogs(raw, Scrubber()))]
        self.assertEqual(labels[:4], ["a", "b", "c", "d"])
        self.assertEqual(labels[25:], ["z"])  # speakers past 26 share "z" and merge

    def test_taxista_live_queries_are_select_only(self):
        from export_app_text import APPS
        dialogs = APPS["taxista"]["dialogs"]
        self.assertIn("live_messages", dialogs["live_comments"])
        self.assertIn("live_transcripts", dialogs["live_speech"])
        for sql in dialogs.values():
            self.assertTrue(sql.upper().startswith("SELECT"))


if __name__ == "__main__":
    unittest.main()
