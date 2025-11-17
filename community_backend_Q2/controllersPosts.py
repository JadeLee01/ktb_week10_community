# controllersPosts.py

from datetime import datetime, timezone
from fastapi import HTTPException
from typing import Optional, Dict, Any, List
from storage import posts, comments, likes, postImages, postSeq, commentSeq
from utils import notFound, forbidden

def ctrlListPosts(skip: int, limit: int, q: Optional[str]):
    data = list(posts.values())

    if q:
        key = q.strip().lower()

        data = [p for p in data if key in p["title"].lower() or key in p["body"].lower()]
    data.sort(key=lambda x: x["createdAt"], reverse=True)
    
    return data[skip: skip + limit]

def ctrlCreatePost(authorId: int, title: str, body: str):
    global postSeq
    postSeq += 1
    pid = postSeq
    now = datetime.now(timezone.utc)
    post = {
        "id": pid,
        "title": title.strip(),
        "body": body.strip(),
        "authorId": authorId,
        "createdAt": now,
        "updatedAt": now,
        "views": 0,
        "likesCount": 0,
        "commentsCount": 0,
    }
    posts[pid] = post
    likes[pid] = set()
    comments[pid] = {}

    return post

def ctrlGetPost(pid: int):
    p = posts.get(pid)
    
    if not p:
        notFound("게시글을 찾을 수 없습니다.")
    
    return p

def ctrlUpdatePost(pid: int, authorId: int, title: str, body: str):
    p = ctrlGetPost(pid)
    
    if p["authorId"] != authorId:
        forbidden("수정 권한이 없습니다.")
    
    p["title"] = title.strip()
    p["body"]  = body.strip()
    p["updatedAt"] = datetime.now(timezone.utc)
    
    return p

def ctrlDeletePost(pid: int, authorId: int):
    p = ctrlGetPost(pid)

    if p["authorId"] != authorId:
        forbidden("삭제 권한이 없습니다.")
    
    del posts[pid]

    return True