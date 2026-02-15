import hmac

import bcrypt

from core.config import settings


def hash_password_for_env(password: str) -> str:
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt()).decode("utf-8")


def authenticate_user(username: str, password: str) -> bool:
    expected_username = settings.AUTH_ADMIN_USERNAME.strip()
    stored_hash = settings.AUTH_ADMIN_PASSWORD_HASH.strip()
    if not expected_username or not stored_hash:
        return False
    if not hmac.compare_digest(username, expected_username):
        return False
    try:
        return bcrypt.checkpw(password.encode("utf-8"), stored_hash.encode("utf-8"))
    except ValueError:
        return False
