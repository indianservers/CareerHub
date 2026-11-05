"""Add placement document associations without changing existing files."""
from alembic import op
import sqlalchemy as sa

revision = '0037_placement_documents'
down_revision = '0036_cloud_storage'
branch_labels = depends_on = None

def upgrade():
    # 0036 uses ORM table creation on fresh installs; existing installations
    # still need these additive columns. Support both paths explicitly.
    inspector = sa.inspect(op.get_bind())
    columns = {column['name'] for column in inspector.get_columns('stored_files')}
    indexes = {index['name'] for index in inspector.get_indexes('stored_files')}
    if 'operation_key' not in columns:
        op.add_column('stored_files', sa.Column('operation_key', sa.String(64), nullable=True))
    if 'ix_stored_files_operation_key' not in indexes:
        op.create_index('ix_stored_files_operation_key', 'stored_files', ['operation_key'], unique=True)
    for name, length in [('document_category', 60), ('student_id', 36), ('company_id', 36), ('offer_id', 36), ('placement_drive_id', 36)]:
        if name not in columns:
            op.add_column('stored_files', sa.Column(name, sa.String(length) if name == 'document_category' else sa.Uuid(as_uuid=False), nullable=True))
    if 'ix_stored_files_student_id' not in indexes:
        op.create_index('ix_stored_files_student_id', 'stored_files', ['student_id'])
    version_columns = {column['name'] for column in inspector.get_columns('document_versions')}
    for name, length in [('filename', 200), ('mime_type', 150)]:
        if name not in version_columns:
            op.add_column('document_versions', sa.Column(name, sa.String(length), nullable=True))
    if op.get_bind().dialect.name == 'postgresql' and op.get_bind().scalar(sa.text("SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='campus_auth')")):
        # The auth-only audit writer validates the document's tenant through
        # the ORM relationship guard; it needs no access to file contents.
        op.execute('GRANT SELECT(id,institution_id) ON public.student_documents TO campus_auth')

def downgrade():
    raise RuntimeError('Document history must not be discarded automatically')
