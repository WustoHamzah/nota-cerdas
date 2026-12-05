from pydantic import BaseModel, Field


class ScanReceiptResponse(BaseModel):
    status: str
    receipt_detected: bool
    merchant_name: str
    purchased_at: str | None
    total_rupiah: int
    subtotal_rupiah: int | None = None
    discount_rupiah: int | None = None
    tax_rupiah: int | None = None
    items_sum_rupiah: int | None = None
    ocr_confidence: float = Field(default=0, ge=0, le=100)
    total_consistent: bool = False
    ocr_variant: str = "unknown"
    suggested_category: str
    category_confidence: float = Field(ge=0, le=1)
    needs_review: bool
    classifier_mode: str
    detector_mode: str = "not_configured_full_image"
    processing_ms: int
    raw_ocr_text: str


class ClassifyTextRequest(BaseModel):
    merchant_name: str = Field(default="", max_length=200)
    description: str = Field(default="", max_length=5000)


class ClassifyTextResponse(BaseModel):
    status: str
    suggested_category: str
    category_confidence: float = Field(ge=0, le=1)
    classifier_mode: str


class DetectReceiptResponse(BaseModel):
    detected: bool
    confidence: float = Field(default=0, ge=0, le=1)
    bbox: list[int]
    image_width: int
    image_height: int
    crop_image_base64: str
    detector_mode: str
    processing_ms: int


class RenderPdfResponse(BaseModel):
    page_count: int
    is_text_pdf: bool
    raw_text: str = ""
    image_base64: str = ""
    image_mime_type: str = "image/jpeg"
    message: str
