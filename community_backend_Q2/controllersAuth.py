# controllersAuth.py

import secrets
from datetime import datetime, timezone
from fastapi import HTTPException
from typing import Dict, Any
from storage import users, emails, nicknames, sessions, userSeq
from utils import normalizeEmail, validatePassword, validateNickname, pwdContext, badRequest, authRequired, notFound

def ctrlSignup(email: str, password: str, nickname: str):
    emailNorm = normalizeEmail(email)
    validatePassword(password)
    validateNickname(nickname)

    if emailNorm in emails:
        badRequest("*중복된 이메일 입니다.")
    
    if nicknames.get(nickname.lower()):
        badRequest("*중복된 닉네임 입니다.")
    
    global userSeq
    userSeq += 1
    uid = userSeq
    users[uid] = {
        "id": uid,
        "email": emailNorm,
        "passwordHash": pwdContext.hash(password),
        "nickname": nickname,
        "createdAt": datetime.now(timezone.utc),
        "avatar": None,
    }
    emails[emailNorm] = uid
    nicknames[nickname.lower()] = uid

    return users[uid]

def ctrlLogin(email: str, password: str):
    emailNorm = normalizeEmail(email)
    uid = emails.get(emailNorm)

    if not uid or not pwdContext.verify(password, users[uid]["passwordHash"]):
        raise HTTPException(401, {"code": "INVALID_CREDENTIALS", "message": "*아이디 또는 비밀번호를 확인해주세요."})
    
    token = secrets.token_urlsafe(24)
    sessions[token] = uid

    return token

def ctrlGetUser(uid: int):
    u = users.get(uid)

    if not u:
        notFound("사용자를 찾을 수 없습니다.")
    
    return u

def ctrlUpdateUser(uid: int, nickname: str):
    validateNickname(nickname)
    u = ctrlGetUser(uid)
    owner = nicknames.get(nickname.lower())
    
    if owner and owner != uid:
        badRequest("*중복된 닉네임 입니다.")
    
    old = u["nickname"]
    
    if old and nicknames.get(old.lower()) == uid:
        del nicknames[old.lower()]
    
    u["nickname"] = nickname
    nicknames[nickname.lower()] = uid
    
    return u

def ctrlDeleteMe(uid: int) -> bool:
    for t, u in list(sessions.items()):
        if u == uid:
            del sessions[t]

    user = users.get(uid)

    if user:
        emails.pop(user["email"], None)

        if user.get("nickname"):
            nicknames.pop(user["nickname"].lower(), None)

    users.pop(uid, None)
    
    return True