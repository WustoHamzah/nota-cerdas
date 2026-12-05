import base64
import logging
import time
from io import BytesIO

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from PIL import Image, ImageOps, UnidentifiedImageError
from starlette.concurrency import run_in_threadpool

from app.api.deps import get_current_user
from app.core.config import settings
from app.models.user import User
from app.schemas.scan import (
    DetectReceiptResponse,
    RenderPdfResponse,
    ScanReceiptResponse,
)
from app.services.receipt_detector import detect_receipt as run_receipt_detector
from app.services.receipt_ocr import process_receipt

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/scan-receipt", tags=["Receipt Scan"])

ALLOWED_CONTENT_TYPES = {
    "image/jpeg", "image/jpg", "image/png", "image/webp", "application/octet-stream"
}


def _open_uploaded_image(content: bytes) -> Image.Image:
    with Image.open(BytesIO(content)) as source:
        image = ImageOps.exif_transpose(source).convert("RGB")
    image.thumbnail((1800, 2400), Image.Resampling.LANCZOS)
    return image


async def _read_upload(file: UploadFile, max_bytes: int) -> bytes:
    content = await file.read(max_bytes + 1)
    await file.close()
    if not content:
        raise HTTPException(status_code=400, detail="File kosong.")
    if len(content) > max_bytes:
        raise HTTPException(status_code=413, detail=f"Ukuran file maksimal {settings.max_upload_size_mb} MB.")
    return content


@router.post("", response_model=ScanReceiptResponse)
async def scan_receipt(
    file: UploadFile = File(..., description="Foto struk JPG, PNG, atau WEBP"),
    current_user: User = Depends(get_current_user),
):
    if file.content_type not in ALLOWED_CONTENT_TYPES:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail="Format file harus JPG, PNG, atau WEBP.",
        )

    content = await _read_upload(file, settings.max_upload_size_mb * 1024 * 1024)
    try:
        with Image.open(BytesIO(content)) as image:
            image.verify()
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(status_code=400, detail="File bukan gambar valid atau dimensinya terlalu besar.")

    started = time.perf_counter()
    try:
        result = await run_in_threadpool(process_receipt, content)
    except Exception:
        logger.exception("Pemrosesan OCR struk gagal.")
        result = {
            "status": "needs_review",
            "receipt_detected": False,
            "merchant_name": "",
            "purchased_at": None,
            "total_rupiah": 0,
            "suggested_category": "Lainnya",
            "category_confidence": 0.0,
            "needs_review": True,
            "classifier_mode": "rule_fallback_v2",
            "raw_ocr_text": "",
        }

    return ScanReceiptResponse(
        **result,
        processing_ms=int((time.perf_counter() - started) * 1000),
    )


@router.post("/detect", response_model=DetectReceiptResponse)
async def detect_receipt_endpoint(
    file: UploadFile = File(..., description="Foto struk JPG, PNG, atau WEBP"),
    current_user: User = Depends(get_current_user),
):
    """Return YOLO crop as JPEG base64 for local Google ML Kit OCR on Android."""
    if file.content_type not in ALLOWED_CONTENT_TYPES:
        raise HTTPException(status_code=415, detail="Format file harus JPG, PNG, atau WEBP.")

    content = await _read_upload(file, settings.max_upload_size_mb * 1024 * 1024)
    try:
        image = _open_uploaded_image(content)
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(status_code=400, detail="File bukan gambar valid atau dimensinya terlalu besar.")

    started = time.perf_counter()
    detection = await run_in_threadpool(run_receipt_detector, image)
    output = BytesIO()
    detection.image.save(output, format="JPEG", quality=80, optimize=True)
    return DetectReceiptResponse(
        detected=detection.detected,
        confidence=round(detection.confidence, 4),
        bbox=list(detection.bbox),
        image_width=image.width,
        image_height=image.height,
        crop_image_base64=base64.b64encode(output.getvalue()).decode("ascii"),
        detector_mode=detection.mode,
        processing_ms=int((time.perf_counter() - started) * 1000),
    )


def _render_pdf(content: bytes) -> RenderPdfResponse:
    import fitz  # PyMuPDF is loaded only when a PDF is submitted.

    try:
        document = fitz.open(stream=content, filetype="pdf")
    except Exception as exc:
        raise HTTPException(status_code=400, detail="PDF rusak atau tidak dapat dibuka.") from exc

    try:
        if document.is_encrypted:
            raise HTTPException(status_code=422, detail="PDF terenkripsi belum didukung.")
        page_count = document.page_count
        if page_count != settings.pdf_max_pages:
            raise HTTPException(
                status_code=422,
                detail=f"Untuk menjaga penggunaan memori, PDF harus berisi tepat {settings.pdf_max_pages} halaman.",
            )

        page = document.load_page(0)
        raw_text = (page.get_text("text") or "").strip()[:12000]

        # Render a compact preview for the existing Flutter scan preview area.
        rect = page.rect
        scale = min(100 / 72, 1500 / max(1, rect.width), 2100 / max(1, rect.height))
        pixmap = page.get_pixmap(matrix=fitz.Matrix(scale, scale), alpha=False)
        image = Image.frombytes("RGB", (pixmap.width, pixmap.height), pixmap.samples)
        image.thumbnail((1500, 2100), Image.Resampling.LANCZOS)
        output = BytesIO()
        image.save(output, format="JPEG", quality=78, optimize=True)

        is_text_pdf = len(raw_text) >= 20
        return RenderPdfResponse(
            page_count=page_count,
            is_text_pdf=is_text_pdf,
            raw_text=raw_text,
            image_base64=base64.b64encode(output.getvalue()).decode("ascii"),
            image_mime_type="image/jpeg",
            message=(
                "Teks PDF berhasil diekstrak; gambar halaman disediakan sebagai pratinjau."
                if is_text_pdf
                else "PDF hasil scan berhasil dirender menjadi gambar untuk YOLO dan OCR."
            ),
        )
    finally:
        document.close()


@router.post("/render-pdf", response_model=RenderPdfResponse)
async def render_receipt_pdf(
    file: UploadFile = File(..., description="PDF satu halaman berisi satu struk"),
    current_user: User = Depends(get_current_user),
):
    """Extract selectable PDF text or render a scanned PDF page to a compact image."""
    content_type = (file.content_type or "").lower()
    filename = (file.filename or "").lower()
    if content_type != "application/pdf" and not filename.endswith(".pdf"):
        raise HTTPException(status_code=415, detail="Dokumen harus berformat PDF.")
    content = await _read_upload(file, settings.max_upload_size_mb * 1024 * 1024)
    return await run_in_threadpool(_render_pdf, content)
