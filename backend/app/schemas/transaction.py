from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator


class TransactionPayload(BaseModel):
    category_id: int = Field(gt=0)
    merchant_name: str = Field(min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=5000)
    purchased_at: date
    total_rupiah: int = Field(gt=0, le=1_000_000_000_000)
    source: Literal["scan", "manual"]
    client_id: str | None = Field(default=None, min_length=8, max_length=64)

    @field_validator("merchant_name")
    @classmethod
    def clean_merchant_name(cls, value: str) -> str:
        cleaned = " ".join(value.split())
        if not cleaned:
            raise ValueError("Nama merchant wajib diisi.")
        return cleaned

    @field_validator("description")
    @classmethod
    def clean_description(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = value.strip()
        return cleaned[:5000] or None

    @field_validator("purchased_at")
    @classmethod
    def no_future_purchase_date(cls, value: date) -> date:
        if value > date.today():
            raise ValueError("Tanggal transaksi tidak boleh melebihi hari ini.")
        return value


class TransactionCreate(TransactionPayload):
    pass


class TransactionUpdate(TransactionPayload):
    pass


class TransactionResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    user_id: int
    category_id: int
    category_name: str
    merchant_name: str
    description: str | None
    purchased_at: date
    total_rupiah: int
    source: Literal["scan", "manual"]
    client_id: str | None = None
    created_at: datetime


class DeleteTransactionResponse(BaseModel):
    status: str
    id: int
