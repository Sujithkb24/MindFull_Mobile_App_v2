import base64
import hashlib
import hmac
import time

from ..core.config import settings


def turn_credentials(uid, ttl=3600):
    username = f'{int(time.time()) + ttl}:{uid}'
    digest = hmac.new(settings.turn_secret.encode(), username.encode(), hashlib.sha1).digest()
    return {'iceServers': [
        {'urls': ['stun:stun.l.google.com:19302']},
        {'urls': [f'turn:{settings.turn_host}:3478?transport=udp', f'turns:{settings.turn_host}:443?transport=tcp'],
         'username': username, 'credential': base64.b64encode(digest).decode()}], 'expiresIn': ttl}
