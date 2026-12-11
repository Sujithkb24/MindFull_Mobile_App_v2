from pydantic_settings import BaseSettings, SettingsConfigDict


class S(BaseSettings):
    model_config = SettingsConfigDict(env_file='.env', extra='ignore')
    rag_token: str = 'dev-rag-token'
    data_dir: str = '../data'
    embed_model: str = 'intfloat/multilingual-e5-small'
    use_firestore: bool = True
    firebase_project_id: str = 'mindfull-local'
    crisis_sim: float = 0.86
    golden_path: str = 'eval/golden.json'
    llm_provider: str = 'none'
    llm_api_key: str = ''
    llm_base_url: str = ''
    llm_model: str = ''
    llm_fast_model: str = ''
    llm_timeout: float = 25.0
    llm_max_tokens: int = 700
    tavily_api_key: str = ''
    web_domains: str = 'who.int,nimh.nih.gov,nhs.uk,mohfw.gov.in,nimhans.ac.in,mind.org.uk,apa.org,helpguide.org'
    web_max_results: int = 4


settings = S()
