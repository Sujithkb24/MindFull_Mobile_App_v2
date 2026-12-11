from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")
    app_env: str = "local"
    firebase_project_id: str = "mindfull-local"
    rag_service_url: str = "http://localhost:8001"
    rag_token: str = "dev-rag-token"
    internal_token: str = "dev-internal-token"
    allowed_origins: str = "http://localhost:5173"
    turn_secret: str = "dev-turn-secret"
    turn_host: str = "localhost"
    data_dir: str = "../data"
    storage_bucket: str = ""
    kms_key_name: str = ""
    institution_id: str = "default"
    min_age: int = 15
    enable_scheduler: bool = True
    seed_dir: str = "../seed"
    llm_provider: str = "none"
    llm_api_key: str = ""
    llm_model: str = "gemini-3.6-flash"
    llm_timeout: float = 20.0
    llm_max_output_tokens: int = 600
    youtube_api_key: str = ""
    spotify_client_id: str = ""
    spotify_client_secret: str = ""
    google_books_api_key: str = ""
    recommendation_timeout: float = 12.0


settings = Settings()
