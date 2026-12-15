# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

from __future__ import annotations

import unittest
from importlib.util import find_spec
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import Mock, patch

from app import text_utils


class _Page:
    def __init__(self, text: str):
        self._text = text

    def extract_text(self):
        return self._text


class PdfOcrFallbackTests(unittest.TestCase):
    def _settings(self):
        return SimpleNamespace(
            ocr_pdf_enabled=True,
            pdf_ocr_fallback_min_chars=200,
        )

    def test_native_pdf_text_does_not_run_ocr(self):
        reader = SimpleNamespace(pages=[_Page("Native text. " * 40)])
        with patch.object(text_utils, "settings", self._settings()), patch.object(
            text_utils, "PdfReader", return_value=reader
        ), patch.object(text_utils, "_ocr_pdf_pages") as ocr:
            result = text_utils.extract_text_from_pdf("example.pdf")
        self.assertIn("Native text", result)
        ocr.assert_not_called()

    def test_sparse_pdf_uses_ocr_fallback(self):
        reader = SimpleNamespace(pages=[_Page("")])
        with patch.object(text_utils, "settings", self._settings()), patch.object(
            text_utils, "PdfReader", return_value=reader
        ), patch.object(text_utils, "_ocr_pdf_pages", return_value="Scanned page content") as ocr:
            result = text_utils.extract_text_from_pdf("scan.pdf")
        self.assertIn("Scanned page content", result)
        ocr.assert_called_once_with("scan.pdf")


    @unittest.skipUnless(find_spec("pdfplumber"), "requires the optional pdf extra")
    def test_pdf_ocr_renders_page_for_ocr(self):
        from PIL import Image

        def check_rendered_page(image_path):
            with Image.open(image_path) as page:
                self.assertEqual(page.format, "PNG")
                self.assertEqual(page.size, (144, 144))
            return "Scanned page content"

        with TemporaryDirectory() as temp_dir:
            pdf_path = Path(temp_dir) / "scan.pdf"
            with Image.new("RGB", (72, 72), "white") as source_page:
                source_page.save(pdf_path, resolution=72)
            with patch("app.vision_embeddings.ocr_image_text", side_effect=check_rendered_page) as ocr:
                self.assertEqual(text_utils._ocr_pdf_pages(str(pdf_path)), "Scanned page content")
            image_path = Path(ocr.call_args.args[0])
            self.assertFalse(image_path.exists())


if __name__ == "__main__":
    unittest.main()
