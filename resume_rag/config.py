import os
from dotenv import load_dotenv

# Load environment variables from .env
load_dotenv()

PG_CONN_STRING = os.getenv("PG_CONN_STRING")
GEMINI_API_KEY = os.getenv("GOOGLE_API_KEY")
CHUNK_SIZE = int(os.getenv("CHUNK_SIZE", 200))
CHUNK_OVERLAP = int(os.getenv("CHUNK_OVERLAP", 50))
