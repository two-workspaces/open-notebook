# Deploy and Host Open Notebook on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/open-notebook-server?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=open-notebook)

[Open Notebook](https://github.com/lfnovo/open-notebook) is an open-source alternative to Google's NotebookLM: collect sources in notebooks (PDFs, Office files, web pages, YouTube videos, audio, plain text), chat with them with citations, search them by meaning, write notes, run transformations such as summaries, and turn a notebook into a multi-speaker podcast. You bring your own AI provider: OpenAI, Anthropic, Google Gemini, OpenRouter, Groq, Mistral, DeepSeek, Ollama or any OpenAI-compatible server. This template runs the official image, pinned to a release, on its own SurrealDB database, with the password and the encryption key generated at deploy.

## About Hosting Open Notebook

- **Locked from the first second.** Open Notebook has one shared password for the web app and its REST API; without it, anyone who finds the address can read your notebooks and spend your AI credits. The template generates `OPEN_NOTEBOOK_PASSWORD` and refuses to start with an empty or short one.
- **Your provider keys encrypted.** Keys you save in the app are encrypted in the database with `OPEN_NOTEBOOK_ENCRYPTION_KEY`, also generated at deploy (upstream's example compose file ships a public placeholder).
- **Two services.** Open Notebook (the web app, the API and the background worker that processes sources and podcasts) and SurrealDB, which holds notebooks, sources, notes, embeddings and settings. SurrealDB is reachable only over Railway's private network, with a generated root password. Uploaded files, generated podcasts and chat history sit on the app's volume, the database on its own. Upstream's background worker doesn't reconnect when SurrealDB restarts, so new sources would stay queued; the template restarts the worker as soon as the database is back.
- **One address.** The browser reaches the API through the web app's own `/api` path, so only one public domain is needed and a custom domain works without changing any variable.
- **A clear page instead of a crash loop.** If the password or key is missing, the database address is wrong, SurrealDB refuses the password or doesn't answer, or the service has too little memory, the domain shows a page that says what to fix.

## Common Use Cases

- A private research notebook: papers, articles and videos in one place, asked questions across all of them
- Study material turned into summaries, notes and audio overviews you listen to on the go
- A NotebookLM-style workspace that runs on the AI provider you choose, including local models through Ollama
- Scripts and integrations on top of the REST API (create notebooks, add sources, ask questions)

## Dependencies for Open Notebook Hosting

- SurrealDB (included)
- An API key for at least one AI provider (OpenAI, Anthropic, Google, OpenRouter, ...) or your own Ollama or OpenAI-compatible server

### Deployment Dependencies

- [Open Notebook on GitHub](https://github.com/lfnovo/open-notebook)
- [Open Notebook documentation](https://github.com/lfnovo/open-notebook/tree/main/docs)
- [Template source on GitHub](https://github.com/two-workspaces/open-notebook)

### Implementation Details

**Sign in.** Wait for the first deploy, open the Open Notebook service's domain and enter `OPEN_NOTEBOOK_PASSWORD` from its **Variables** tab. The browser keeps it until you sign out. To change it, edit the variable and redeploy.

**Add an AI provider.** Open **Manage → Models**, add a credential for your provider (the key is encrypted with `OPEN_NOTEBOOK_ENCRYPTION_KEY`), then pick the models to use for chat, embeddings (needed for search and Ask), speech and transcription. You can also put a key in `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `GOOGLE_API_KEY` or `OPENROUTER_API_KEY` before deploying; the app then offers to move it into its database. Keep the encryption key once keys are saved: with a different one they can't be decrypted and have to be entered again.

**Add sources.** In a notebook, **Add Source** takes a link, a file upload (PDF, Word, PowerPoint, Excel, EPUB, Markdown, audio, video) or pasted text. The worker extracts the text in the background, then embeds it and runs your chosen transformations with your provider. Uploads up to 100 MB.

**REST API.** Every call needs `Authorization: Bearer <OPEN_NOTEBOOK_PASSWORD>`, for example `curl -H "Authorization: Bearer $PASSWORD" https://your-domain/api/notebooks`. Only `/api/auth/status` and `/api/config` (version and database status) answer without it.

**YouTube sources.** YouTube blocks requests from datacenter addresses, Railway's included, so transcripts may fail; upstream supports a residential proxy (`CCORE_YOUTUBE_PROXY`) or a cookies file.

**Optional extractors.** Docling (OCR, scanned PDFs, images) and a local Crawl4AI browser are off, as upstream ships them: each downloads hundreds of MB to a few GB on first start and needs much more memory. Set `OPEN_NOTEBOOK_ENABLE_DOCLING=true` (or `OPEN_NOTEBOOK_ENABLE_CRAWL4AI=true`) and give the service more memory if you need them.

**Memory.** Open Notebook runs two Python processes (the API and the worker) and the Next.js web server: about 0.35–0.45 GB at rest, and about 0.75 GB once the worker has processed a PDF (it keeps the extraction libraries loaded). Give it 1 GB or more; below 900 MB the domain shows a page asking for more memory instead of processes being killed mid-job, so it doesn't fit the Free plan's 0.5 GB per service. SurrealDB uses about 0.15–0.3 GB for one person's notebooks, and more (up to 0.85 GB measured) under many concurrent searches. Measured on Railway with each service capped at 1 GB: 12 parallel browsers and API clients plus link and PDF sources processing, every request answered.

**Upgrades.** The template pins an Open Notebook release and a SurrealDB 2.x release. Each new release is tested and pushed to the template's repository, and Railway offers it to your deploys as an update; the API migrates the database on its next start.

## Why Deploy Open Notebook on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying Open Notebook on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.

---

This is an independent community template, not affiliated with or endorsed by the Open Notebook project or SurrealDB. Open Notebook is licensed under MIT; the template's own files are MIT.
