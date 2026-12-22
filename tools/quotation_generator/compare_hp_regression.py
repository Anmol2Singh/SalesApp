#!/usr/bin/env python3
"""
tools/quotation_generator/compare_hp_regression.py

Compares a generated Heat Pump PDF against a baseline PDF:
1. Exact page count match
2. Extracted text equality per page
3. Visual similarity >= 99.9% per page at 150 DPI
"""

import json
import sys
import os
import pypdf
import pypdfium2 as pdfium
from PIL import Image, ImageChops, ImageStat

def verify_fixture(pages, expected):
    """Check the source quote independently of the golden PDF."""
    if len(pages) != expected["pages"]:
        raise ValueError("Unexpected page count for this quote type")
    text = ["".join(page.split()).replace(",", "") for page in pages]
    prices = text[2]
    rows = prices.split("SubTotal", 1)[0]
    totals = (f'SubTotal₹{expected["subtotal"]}GSTAmount₹{expected["gst"]}'
              f'TOTAL₹{expected["total"]}')
    if totals not in prices:
        raise ValueError("Subtotal, GST or total differs from the quotation")
    if rows.count("Transporttosite") != 1 or rows.count("Installation") != 1:
        raise ValueError("Missing or duplicated service row")
    if "Make:" in rows.split("Transporttosite", 1)[1]:
        raise ValueError("A service row contains the equipment description")
    for item in expected["extras"]:
        label = "".join(item.split())
        if rows.count(label) != 1 or not rows.split(label)[1].split("%", 1)[-1].startswith("Extra"):
            raise ValueError(f"Incorrect extra charge label for {item}")
    if "TECHNICALSPECIFICATION" not in prices or "Warranty" not in text[-3]:
        raise ValueError("Technical specifications or warranty are missing")
    acceptance = text[-2]
    if expected["reference"] not in acceptance or f'₹{expected["total"]}' not in acceptance:
        raise ValueError("Acceptance letter does not match the quotation")
    model = expected["model"]
    if model is None:
        if "ModelNo" in acceptance:
            raise ValueError("Tank quote contains a pump model")
    elif "ModelNo" + model not in acceptance or model not in prices:
        raise ValueError("The acceptance letter or specification shows the wrong model")


def compare_pdfs(baseline_pdf_path, generated_pdf_path, min_similarity=99.9, dpi=150,
                 expected=None):
    if not os.path.exists(baseline_pdf_path):
        print(f"ERROR: Baseline PDF not found: {baseline_pdf_path}")
        return False
    if not os.path.exists(generated_pdf_path):
        print(f"ERROR: Generated PDF not found: {generated_pdf_path}")
        return False

    base_pdf = pdfium.PdfDocument(baseline_pdf_path)
    gen_pdf = pdfium.PdfDocument(generated_pdf_path)

    base_pages = len(base_pdf)
    gen_pages = len(gen_pdf)

    print(f"Comparing: {os.path.basename(baseline_pdf_path)} vs {os.path.basename(generated_pdf_path)}")
    print(f"Page counts: Baseline={base_pages}, Generated={gen_pages}")

    if base_pages != gen_pages:
        print(f"FAIL: Page count mismatch! Expected {base_pages}, got {gen_pages}")
        return False

    # Check text equality
    base_reader = pypdf.PdfReader(baseline_pdf_path)
    gen_reader = pypdf.PdfReader(generated_pdf_path)

    generated_text = [page.extract_text() for page in gen_reader.pages]
    if expected is not None:
        try:
            verify_fixture(generated_text, expected)
        except ValueError as error:
            print(f"FAIL: {error}")
            return False

    for i in range(base_pages):
        base_text = " ".join(base_reader.pages[i].extract_text().split())
        gen_text = " ".join(generated_text[i].split())
        if base_text != gen_text:
            print(f"FAIL: Text mismatch on page {i+1}!")
            print(f"  Baseline:  {base_text[:100]}...")
            print(f"  Generated: {gen_text[:100]}...")
            return False

    # Check image similarity at 150 DPI
    scale = dpi / 72.0
    for i in range(base_pages):
        base_img = base_pdf[i].render(scale=scale).to_pil().convert("RGB")
        gen_img = gen_pdf[i].render(scale=scale).to_pil().convert("RGB")

        if base_img.size != gen_img.size:
            print(f"FAIL: Image dimension mismatch on page {i+1}: {base_img.size} vs {gen_img.size}")
            return False

        diff = ImageChops.difference(base_img, gen_img)
        stat = ImageStat.Stat(diff)
        mean_diff = sum(stat.mean) / len(stat.mean)
        # Similarity percentage: 255 mean difference is 0% similarity, 0 mean difference is 100% similarity
        similarity = 100.0 - (mean_diff / 255.0 * 100.0)

        print(f"Page {i+1}: similarity={similarity:.4f}%, mean_diff={mean_diff:.4f}")
        if similarity < min_similarity:
            print(f"FAIL: Page {i+1} similarity {similarity:.4f}% is below required {min_similarity}%")
            return False

    print("PASS: Heat Pump regression check passed (>= 99.9% similarity, identical page count & text)")
    return True

if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: python compare_hp_regression.py <baseline_pdf> <generated_pdf> [min_similarity]")
        sys.exit(1)
    base_pdf = sys.argv[1]
    gen_pdf = sys.argv[2]
    min_sim = float(sys.argv[3]) if len(sys.argv) > 3 else 99.9
    expected = json.loads(sys.argv[4]) if len(sys.argv) > 4 else None
    ok = compare_pdfs(base_pdf, gen_pdf, min_similarity=min_sim, expected=expected)
    sys.exit(0 if ok else 1)
