from decimal import Decimal
from pydantic import BaseModel, ConfigDict, Field, field_validator


class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True)


class Credentials(Strict):
    # Passwords are opaque secrets: whitespace is part of the password.
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=False)

    @field_validator('email', 'name', 'role', 'student_id', 'token', mode='before', check_fields=False)
    @classmethod
    def normalize_nonsecret(cls, value):
        return value.strip() if isinstance(value, str) else value


class Login(Credentials):
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=1, max_length=256)
    remember: bool = True


class PasswordChange(Credentials):
    current_password: str = Field(min_length=1, max_length=256)
    new_password: str = Field(min_length=12, max_length=256)


class StudentInput(Strict):
    full_name: str = Field(min_length=2, max_length=150)
    roll_number: str = Field(min_length=1, max_length=60)
    registration_number: str = Field(min_length=1, max_length=60)
    department_id: str | None = None
    course_id: str | None = None
    batch_id: str | None = None
    identity: dict = Field(default_factory=dict)


class CompanyInput(Strict):
    name: str = Field(min_length=2, max_length=200)
    website: str = Field(default='', max_length=300)
    industry: str = Field(default='', max_length=100)
    status: str = 'prospect'
    details: dict = Field(default_factory=dict)

    @field_validator('status')
    @classmethod
    def status_valid(cls, value):
        if value not in {'prospect', 'contacted', 'interested', 'confirmed', 'active', 'completed', 'archived'}:
            raise ValueError('Invalid relationship status')
        return value


class SectionInput(Strict):
    data: dict


class SemesterInput(Strict):
    number: int = Field(ge=1, le=20)
    sgpa: Decimal | None = Field(default=None, ge=0, le=10, max_digits=5, decimal_places=2)
    cgpa: Decimal | None = Field(default=None, ge=0, le=10, max_digits=5, decimal_places=2)
    total_credits: int = Field(default=0, ge=0)
    earned_credits: int = Field(default=0, ge=0)
    academic_year: str = Field(default='', max_length=20)


class UserInput(Credentials):
    name: str = Field(min_length=2, max_length=150)
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=12, max_length=256)
    role: str
    student_id: str | None = None


class InstitutionInput(Strict):
    name: str = Field(min_length=2, max_length=200)
    code: str = Field(min_length=2, max_length=40)
    config: dict = Field(default_factory=dict)
    editable_fields: list[str] = Field(default_factory=lambda: ['skills', 'certifications'])


class UserUpdate(Strict):
    active: bool
    role: str


class ResetRequest(Strict):
    email: str = Field(min_length=3, max_length=254)


class ResetPassword(Credentials):
    token: str = Field(min_length=20, max_length=200)
    password: str = Field(min_length=12, max_length=256)
