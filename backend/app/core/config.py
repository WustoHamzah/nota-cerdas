from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "NotaCerdas API"
    environment: str = "development"
    database_url: str = "sqlite:///./notacerdas.db"
    jwt_secret_key: str = ""
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 10080
    cors_origins: str = "*"
    max_upload_size_mb: int = 8
    ocr_timeout_seconds: int = 20
    yolo_model_path: str = "backend/models/receipt_detector.onnx"
    yolo_confidence: float = 0.25
    yolo_image_size: int = 512
    yolo_cpu_threads: int = 2
    pdf_max_pages: int = 1

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    @property
    def allowed_origins(self) -> list[str]:
        if self.cors_origins.strip() == "*":
            return ["*"]
        return [origin.strip().rstrip("/") for origin in self.cors_origins.split(",") if origin.strip()]

    def validate_security(self) -> None:
        secret = self.jwt_secret_key.strip()
        placeholders = {"", "CHANGE_THIS_SECRET_KEY_BEFORE_DEPLOYMENT", "GANTI_DENGAN_SECRET_RANDOM_MINIMAL_32_KARAKTER"}
        if secret in placeholders or len(secret) < 32:
            raise RuntimeError(
                "JWT_SECRET_KEY belum aman. Jalankan backend/run_backend.ps1 agar secret acak dibuat, "
                "atau isi .env dengan secret acak minimal 32 karakter."
            )
        if self.access_token_expire_minutes < 5 or self.access_token_expire_minutes > 43200:
            raise RuntimeError("ACCESS_TOKEN_EXPIRE_MINUTES harus berada pada rentang 5–43200.")


settings = Settings()
