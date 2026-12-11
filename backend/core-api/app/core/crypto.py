import base64
import os

from cryptography.fernet import Fernet

from .config import settings


class LocalKeyService:
    def __init__(self):
        path = os.path.join(settings.data_dir, 'kms.key')
        os.makedirs(settings.data_dir, exist_ok=True)
        if not os.path.exists(path):
            with open(path, 'wb') as f:
                f.write(Fernet.generate_key())
            os.chmod(path, 0o600)
        with open(path, 'rb') as f:
            self.f = Fernet(f.read())

    def encrypt(self, s):
        return 'enc:' + self.f.encrypt(s.encode()).decode()

    def decrypt(self, s):
        return self.f.decrypt(s[4:].encode()).decode() if s and s.startswith('enc:') else s


class GcpKeyService:
    def __init__(self):
        from google.cloud import kms
        self.c = kms.KeyManagementServiceClient()
        self.name = settings.kms_key_name

    def encrypt(self, s):
        r = self.c.encrypt(request={'name': self.name, 'plaintext': s.encode()})
        return 'enc:' + base64.b64encode(r.ciphertext).decode()

    def decrypt(self, s):
        if not s or not s.startswith('enc:'):
            return s
        r = self.c.decrypt(request={'name': self.name, 'ciphertext': base64.b64decode(s[4:])})
        return r.plaintext.decode()


_k = None


def keys():
    global _k
    if _k is None:
        _k = GcpKeyService() if settings.app_env == 'gcp' else LocalKeyService()
    return _k
