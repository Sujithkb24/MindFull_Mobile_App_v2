# RAG pipeline (agentic, with memory)

Phase 1, `POST /internal/rag/query` (app/pipeline.py, app/agent.py)
1. Safety gate (deterministic, before any LLM): crisis, out of scope, greeting or thanks use fixed templates.
2. Retrieval decision (decision.py): question words, bare topics and follow-ups retrieve; venting and plain statements skip retrieval.
3. Local RAG (local.py): hybrid dense plus BM25 over the reviewed knowledge base.
4. Web search (websearch.py): Tavily, only if `rag.webSearch` is on, a key is set, the student is not a minor and the best local score is below `webThreshold`. The query is built only from a fixed wellness vocabulary, never from the message text, and restricted to `WEB_DOMAINS`.
5. Combine, LLM relevance evaluation (evaluator.py): grades 0 to 3 per passage. Failure or invalid JSON leads to fallback ranking (hybrid score, local passages only; web passages are dropped).
6. Select, merge and deduplicate (context.py), then prompt builder (prompt.py): rules, profile, memory, last 6 turns, reference passages, all fenced as data.
7. LLM generation (llm.py), then output guard (guard.py): rejects dosage, diagnosis and self-harm method text. Rejected or failed output falls back to the extractive answer.

Phase 2, called by the Core API only when the student turned on `chatMemory`
- `POST /internal/rag/reflect/turn`: mood and reflection for the latest turns, and whether the episode ended.
- `POST /internal/rag/reflect/episode`: episode summary, pattern detection, consolidation into long-term memory.
- Core API stores `chat_memory/{uid}`, `chat_episodes` and per-session mood samples. Idle sessions are closed by the `chat-episodes` job every 15 minutes (30 minutes idle).
- Students can view or delete memory at `GET/DELETE /chat/memory`; switching `chatMemory` off deletes it. Counsellors and parents never see memory, mood samples or reflections.

Configuration (rag-service/.env): `LLM_PROVIDER` (none, anthropic, gemini, openai, grok), `LLM_API_KEY`, `LLM_MODEL` (Gemini default: `gemini-3.6-flash`), `LLM_FAST_MODEL`, `LLM_BASE_URL` (any OpenAI-compatible server such as Ollama), `TAVILY_API_KEY`, `WEB_DOMAINS`.
With `LLM_PROVIDER=none` the service behaves exactly as before (extractive answers).
app_config.rag flags: `generation`, `webSearch` (default false), `webThreshold`, `memoryEnabled`.
