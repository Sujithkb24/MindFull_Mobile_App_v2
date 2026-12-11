import firebase_admin
from google.cloud import firestore

from .config import settings

_db = None


def init():
    if not firebase_admin._apps:
        firebase_admin.initialize_app(options={'projectId': settings.firebase_project_id})


def get_db():
    global _db
    if _db is None:
        init()
        _db = firestore.AsyncClient(project=settings.firebase_project_id)
    return _db
