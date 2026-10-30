"""Persisted reviews; resumes remain in the private document store."""
from sqlalchemy import ForeignKey, JSON, String
from sqlalchemy.orm import Mapped, mapped_column
from .core import Base
from .models import Scoped


class ResumeAnalysis(Scoped, Base):
    __tablename__ = 'ruhi_resume_analyses'
    document_id: Mapped[str] = mapped_column(ForeignKey('student_documents.id'), index=True)
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    checksum: Mapped[str] = mapped_column(String(64))
    document_version: Mapped[int]
    model: Mapped[str] = mapped_column(String(200))
    prompt_version: Mapped[str] = mapped_column(String(40), default='ruhi-1')
    job_description_hash: Mapped[str] = mapped_column(String(64))
    report: Mapped[dict] = mapped_column(JSON)
