# Ruhi Robo and AI Resume Analyzer

## Local trained NLP

Version 2 expands training to **1,400 synthetic examples**. It adds everyday wording such as “Bring me the most recently updated students”, “Locate HR contacts mentioning Acme”, “Which companies have an empty website?” and “Arrange students using CGPA, large to small”. The [200-phrase challenge report](ruhi_nlp_challenge.json) records the version-1 baseline and version-2 results. This challenge was used during development; it is not a blind accuracy estimate. The separate original 200-example holdout still passes, and tests execute both sets through the real chat API while checking expected fixture totals.

Filtered count questions now work locally: **How many active students?**, **Please count passed students**, and **How many verified certifications are there?** reuse the approved filter command and count only its results. “Show these records” retains that same filter. Unsupported extra conditions still require clarification. Typo corrections remain suggestions requiring an officer click; no silent spelling correction changes a query.

Ruhi now fits a TF-IDF nearest-example intent classifier across all 200 command IDs. Its 1,400 synthetic training utterances learn a vocabulary and inverse document frequencies; runtime retrieval uses weighted unigram/bigram cosine similarity, a confidence threshold and a separation margin. A small domain synonym map and explicit slot/negation guards support phrases such as **How many learners are there?**, **List active employers**, **Find recruiters matching Acme** and **Identify students where department is absent**. The UI displays the interpreted command so the officer can inspect the interpretation. Scores are similarity values, not calibrated probabilities.

Rebuild using `.venv/Scripts/python scripts/train_ruhi_nlp.py`, then restart the API to load the artifact. Training is deterministic and uses no student profiles, resumes, user chats or external API. The model is packaged as `backend/app/ruhi_nlp_model.json` and requires no new dependencies. This is a small trained intent retriever, not TensorFlow or LLM fine-tuning.

The development corpus contains 400 synthetic paraphrases used to refine recognition. A separate 200-example synthetic test set covers every command once; preprocessing feature signatures do not overlap training or development. The current run correctly maps all 200 test phrases. This narrow template-held-out result does not establish accuracy on real officer conversations. [Detailed predictions](ruhi_nlp_evaluation.json) record the expected command, actual interpretation, extracted search value and correctness. Tests also exercise all 200 paraphrases through the real chat-to-grid API and check 20 unsupported/ambiguous requests, domain synonyms, officer-only access and tenant isolation. Uncertain requests return clarification suggestions; unsupported operations and extra filters are never intentionally discarded. External LLM fallback still requires explicit consent.

Ruhi Robo now supports local conversational follow-ups. After a data command, use **Next page**, **Previous page**, **Count these**, **Show these records**, **Sort ascending** or **Sort descending**. Search text and fixed filters are retained. Sorting uses the dataset's documented sort field; the UI exposes the source API, search, filters, sort field and page under **Query details**. Results are live, so concurrent record changes can affect subsequent pages. Follow-ups are available as action chips, and answers can be copied.

The server signs query context for 15 minutes and binds it to the current officer and institution. A modified, expired or different officer's context returns HTTP 409. Context never grants access: every request still passes the officer role guard and the existing dataset permission checks. Raw retrieved records and query-context tokens are excluded from the LLM payload. Clearing or closing the chat discards its local context.

Use **Show saved resume reviews** or **Show saved resume reviews for Rahul** to retrieve existing reports without calling the LLM. Results identify current, outdated and not-yet-analyzed resumes. Clicking a result opens its selected resume in the officer analyzer. **Open the resume analyzer** is also a local command. Creating a new analysis still requires the configured LLM and explicit processing consent.

Students upload a text-based PDF from their own **Profile → Documents → Upload resume**. The limit is 5 MB. Students may replace their own resume using **Submit new version**. Other student profile and document writes remain restricted. Existing private storage, PDF active-content inspection, production malware scanning and document version history apply.

Placement officers open **Placement → AI Resume Analyzer** (`/placement/resumes`). Search students, optionally paste a company job description, enable LLM processing and select **Analyze resume**. A report reviews 14 areas: role alignment, technical skills, skill evidence, projects, internships, education, certifications, achievements, measurable impact, clarity, structure, action verbs, keyword context and completeness. Reports include feedback, exact resume excerpts, improvements and interview questions. Quoted evidence is checked against the extracted PDF text. Claims remain unverified. General generated advice still requires review. No numerical employability score or automatic selection is produced.

Reports are saved with document version, checksum, model, prompt version and job-description hash. Replacing a resume marks its prior report outdated. Concurrent replacement prevents saving a report against the wrong version. Officers can view the latest saved report for each uploaded document. Scanned PDFs require OCR, which is not implemented; analysis accepts up to 20 pages and 40,000 extracted characters. DOCX is not accepted by the student document store.

The bottom-right headset button opens **Ruhi Bot**, exclusively for the `officer` role. Students and assistants cannot see the icon or access any Ruhi API, including status and the command catalog. Server authorization checks the actual role, not a client-supplied flag or an `admin.write` grant. Student resume upload remains available through the separate profile document API. Mixed student/officer accounts are denied Ruhi access.

Ruhi offers **200 executable commands across 20 placement datasets**, backed by the same scoped services as `POST /api/v1/grids/{module}/query`. Open the book icon in chat to search all commands, expected results and API mappings. The [searchable reference](RUHI_COMMANDS.html) and [JSON catalog](ruhi_commands.json) list every command. Exact phrases and `command 1` through `command 200` execute locally without an LLM or external-processing consent. Search commands require a query. Free-form paraphrases use the configured LLM to choose a fixed command; arbitrary filters, generated SQL and record mutations are not allowed. Unsupported requests should prompt clarification. All returned facts come from server queries. Lists are capped at ten rows and group previews at 50 groups. Counts refer to records rather than necessarily distinct students. Null data is explicitly missing.

The catalog covers students, academics, backlog attempts, skills, certifications, companies, HR contacts, follow-ups, communication deliveries, jobs, drives, applications, interviews, attendance, assessments, offers, joining, placement records, shortlists and eligibility. Each dataset supports list, count, text search, group, two fixed filters, missing/recorded field checks and ascending/descending order. No message-sending or data changes occur. `GET /api/v1/ruhi/commands` exposes the officer-only catalog; `POST /api/v1/ruhi/commands/{command_id}/execute` executes the fixed command with optional `query` in its JSON body. The same commands can be entered through `/chat`.

Ruhi also supports general placement advice, name/code student lookup, company lookup and opening the resume queue. Generated advice is separate from record facts. Retrieved app records remain local and are not sent to the LLM. Chat is transient and can be cleared; closing the dialog discards its history. No custom NLP model is trained on student data.

## Connect an LLM

Set server environment variables (also listed in `.env.example`):

```dotenv
RUHI_API_URL=https://api.openai.com/v1/chat/completions
RUHI_API_KEY=<server-only key>
RUHI_MODEL=<your enabled model with JSON mode support>
RUHI_DAILY_USER=30
RUHI_DAILY_TENANT=300
```

The full endpoint is configurable for an OpenAI-compatible provider. It must use trusted public HTTPS, accept Chat Completions with `response_format: {"type":"json_object"}`, `max_completion_tokens` and `store:false`, and return `choices[0].message.content` as JSON. See [official API JSON mode documentation](https://developers.openai.com/api/docs/guides/structured-outputs?api-mode=chat). All output is validated server-side; unsupported providers fail explicitly. No key is sent to the browser. Redirects are disabled, response size is bounded and upstream errors are sanitized. Requests time out after 22 seconds, without automatic retries. There is a five-requests-per-minute user limit and configurable daily user/institution attempt budgets, including failed provider calls. PostgreSQL budget reservation uses a transaction advisory lock across workers. PDF text extraction runs in a thread; the overall request timeout still applies.

The user explicitly enables processing in each UI. Resume analysis transmits extracted resume text and the supplied job description, which can contain personal information; configure a provider approved for that data. Chat transmits the user's message and up to eight prior conversational turns. `store:false` is requested; the provider's own retention and contractual terms still apply. There is no automatic training on uploaded resumes. NLP uses the configured pretrained LLM for intent extraction; custom fine-tuning and TensorFlow are not part of this feature.

Run migrations and restart the backend after setting the variables:

```powershell
.venv/Scripts/python -m alembic -c backend/alembic.ini upgrade head
```

For separated production database roles, rerun the existing administrator provisioning workflow after migration. It blocks student reads of `ruhi_resume_analyses` and grants the narrow auth service usage-budget writes and resume document-type initialization. Student retrieval continues through the restricted student connection. No production deployment or real-provider validation is implied by mocked tests.

## Verification

`backend/tests/test_ruhi.py` covers own-resume upload, officer-only analysis, cross-institution isolation, evidence validation, stale report detection, read-only intent authorization, provider response handling and budgets. `frontend/test/ruhi_test.dart` covers chat consent, retrieved links and connection state. Existing document/security tests should run alongside these tests.
