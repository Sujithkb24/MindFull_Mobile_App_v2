import os

from .config import settings


class LocalBlobStore:
    def put(self, path, data: bytes):
        p = os.path.join(settings.data_dir, path)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'wb') as f:
            f.write(data)
        return path

    def get(self, path):
        p = os.path.join(settings.data_dir, path)
        if not os.path.exists(p):
            return None
        with open(p, 'rb') as f:
            return f.read()


class GcsBlobStore:
    def __init__(self):
        from google.cloud import storage
        self.b = storage.Client().bucket(settings.storage_bucket)

    def put(self, path, data: bytes):
        self.b.blob(path).upload_from_string(data)
        return path

    def get(self, path):
        b = self.b.blob(path)
        return b.download_as_bytes() if b.exists() else None


_b = None


def blobs():
    global _b
    if _b is None:
        _b = GcsBlobStore() if settings.app_env == 'gcp' else LocalBlobStore()
    return _b
