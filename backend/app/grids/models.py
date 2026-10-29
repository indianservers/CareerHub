from sqlalchemy import String,JSON,DateTime,ForeignKey,UniqueConstraint
from sqlalchemy.orm import Mapped,mapped_column
from ..models import Scoped
from ..core import Base
class GridView(Scoped,Base):
    __tablename__='placement_grid_views'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    module:Mapped[str]=mapped_column(String(80))
    name:Mapped[str]=mapped_column(String(100))
    shared:Mapped[bool]=mapped_column(default=False)
    layout:Mapped[dict]=mapped_column(JSON)
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('user_id','module','name'),)
class GridToken(Scoped,Base):
    __tablename__='placement_grid_tokens'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    module:Mapped[str]=mapped_column(String(80))
    kind:Mapped[str]=mapped_column(String(20))
    payload:Mapped[dict]=mapped_column(JSON)
    fingerprint:Mapped[str]=mapped_column(String(64))
    expires_at:Mapped[object]=mapped_column(DateTime(timezone=True))
    used:Mapped[bool]=mapped_column(default=False)
