import os
import json
import psycopg2
from dotenv import load_dotenv
from google import genai

from config import PG_CONN_STRING, CHUNK_SIZE, CHUNK_OVERLAP
from utils.extractors import extract_pdf, extract_docx, extract_pptx, extract_txt
from utils.chunker import clean_text, chunk_text

# -----------------------------
# LOAD ENV
# -----------------------------
load_dotenv()

# -----------------------------
# GEMINI CLIENT (ONCE)
# -----------------------------
client = genai.Client(api_key=os.getenv("GOOGLE_API_KEY"))

# -----------------------------
# POSTGRES STORAGE
# -----------------------------
def store_chunk(cur, content, embedding, metadata):
    cur.execute(
        """
        INSERT INTO documents (content, embedding, metadata)
        VALUES (%s, %s, %s)
        """,
        (content, embedding, json.dumps(metadata))
    )

# -----------------------------
# GEMINI EMBEDDING
# -----------------------------
def embed_chunk(text: str):
    response = client.models.embed_content(
        model="text-embedding-004",
        contents=text
    )
    return response.embeddings[0].values

# -----------------------------
# FILE INGESTION
# -----------------------------
def ingest_file(cur, path):
    ext = os.path.splitext(path)[1].lower()

    if ext == ".pdf":
        text = extract_pdf(path)
    elif ext == ".docx":
        text = extract_docx(path)
    elif ext == ".pptx":
        text = extract_pptx(path)
    elif ext == ".txt":
        text = extract_txt(path)
    else:
        print(f"[SKIP] Unsupported file type: {path}")
        return

    text = clean_text(text)
    chunks = chunk_text(text, CHUNK_SIZE, CHUNK_OVERLAP)

    print(f"[INFO] {path} -> {len(chunks)} chunks")

    for i, chunk in enumerate(chunks):
        embedding = embed_chunk(chunk)
        metadata = {
            "source": os.path.basename(path),
            "chunk_index": i
        }
        store_chunk(cur, chunk, embedding, metadata)

# -----------------------------
# MAIN FUNCTION
# -----------------------------
def main():
    files_to_ingest = ["AnantaResume.pdf"]

    conn = psycopg2.connect(PG_CONN_STRING)
    cur = conn.cursor()

    for f in files_to_ingest:
        if os.path.exists(f):
            ingest_file(cur, f)
        else:
            print(f"[WARN] File not found: {f}")

    conn.commit()
    cur.close()
    conn.close()

    print("[DONE] All files ingested!")

# -----------------------------
# RUN
# -----------------------------
if __name__ == "__main__":
    main()
