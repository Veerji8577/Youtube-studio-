import unittest

from fastapi import HTTPException

from main import validate_shorts_url


class ShortsUrlTests(unittest.TestCase):
    def test_normalizes_valid_shorts_url_and_discards_tracking(self):
        self.assertEqual(
            validate_shorts_url("http://m.youtube.com/shorts/abc_def-1234?feature=share"),
            "https://www.youtube.com/shorts/abc_def-1234",
        )

    def test_rejects_non_shorts_and_non_youtube_urls(self):
        for url in (
            "https://youtube.com/watch?v=abc_def-1234",
            "https://youtube.com.evil.example/shorts/abc_def-1234",
            "https://example.com/shorts/abc_def-1234",
            "file:///shorts/abc_def-1234",
        ):
            with self.subTest(url=url), self.assertRaises(HTTPException) as raised:
                validate_shorts_url(url)
            self.assertEqual(raised.exception.status_code, 422)


if __name__ == "__main__":
    unittest.main()
