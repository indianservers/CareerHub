CREATE TABLE placement_notification_events (
	event_type VARCHAR(60) NOT NULL, 
	entity_id VARCHAR(36) NOT NULL, 
	payload JSON NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_placement_notification_events_institution_id ON placement_notification_events (institution_id);

CREATE TABLE placement_policy_versions (
	version INTEGER NOT NULL, 
	name VARCHAR(160) NOT NULL, 
	rules JSON NOT NULL, 
	created_by UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, version), 
	FOREIGN KEY(created_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_placement_policy_versions_institution_id ON placement_policy_versions (institution_id);

ALTER TABLE recruitment_drives ADD COLUMN description TEXT;

ALTER TABLE recruitment_drives ADD COLUMN academic_year VARCHAR(20);

ALTER TABLE recruitment_drives ADD COLUMN eligible_batch_ids JSON;

ALTER TABLE recruitment_drives ADD COLUMN meeting_url VARCHAR(500);

ALTER TABLE recruitment_drives ADD COLUMN internal_notes TEXT;

ALTER TABLE recruitment_drives ADD COLUMN assistant_id UUID;

ALTER TABLE recruitment_drives ADD FOREIGN KEY (assistant_id) REFERENCES users (id);

CREATE INDEX ix_student_qualifications_institution_id ON student_qualifications (institution_id);

CREATE INDEX ix_student_qualifications_student_id ON student_qualifications (student_id);

CREATE TABLE drive_attachments (
	drive_id UUID NOT NULL, 
	filename VARCHAR(200) NOT NULL, 
	storage_key VARCHAR(100) NOT NULL, 
	checksum VARCHAR(64) NOT NULL, 
	shared_with_students BOOLEAN NOT NULL, 
	uploaded_by UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(drive_id) REFERENCES recruitment_drives (id), 
	FOREIGN KEY(uploaded_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_drive_attachments_institution_id ON drive_attachments (institution_id);

CREATE TABLE placement_bulk_operations (
	actor_id UUID NOT NULL, 
	kind VARCHAR(40) NOT NULL, 
	drive_id UUID NOT NULL, 
	payload JSON NOT NULL, 
	preview JSON NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	result JSON, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	idempotency_key VARCHAR(80) NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, actor_id, idempotency_key), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(drive_id) REFERENCES recruitment_drives (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_placement_bulk_operations_institution_id ON placement_bulk_operations (institution_id);

ALTER TABLE interview_rounds ADD COLUMN assessment_type VARCHAR(40);

ALTER TABLE interview_rounds ADD COLUMN duration_minutes INTEGER;

ALTER TABLE interview_rounds ADD COLUMN maximum_score NUMERIC(8, 3);

ALTER TABLE interview_rounds ADD COLUMN passing_score NUMERIC(8, 3);

ALTER TABLE interview_rounds ADD COLUMN rubric JSON;

ALTER TABLE interview_rounds ADD COLUMN record_version INTEGER;

ALTER TABLE interview_rounds ADD COLUMN status VARCHAR(30);

CREATE TABLE placement_policy_exceptions (
	policy_id UUID NOT NULL, 
	student_id UUID NOT NULL, 
	job_role_id UUID, 
	rule_keys JSON NOT NULL, 
	reason TEXT NOT NULL, 
	approved_by UUID NOT NULL, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(policy_id) REFERENCES placement_policy_versions (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(job_role_id) REFERENCES drive_job_roles (id), 
	FOREIGN KEY(approved_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_placement_policy_exceptions_student_id ON placement_policy_exceptions (student_id);

CREATE INDEX ix_placement_policy_exceptions_institution_id ON placement_policy_exceptions (institution_id);

ALTER TABLE student_interviews ADD COLUMN ends_at TIMESTAMP WITH TIME ZONE;

ALTER TABLE student_interviews ADD COLUMN venue VARCHAR(200);

ALTER TABLE student_interviews ADD COLUMN meeting_url VARCHAR(500);

ALTER TABLE student_interviews ADD COLUMN interviewer_name VARCHAR(160);

ALTER TABLE student_interviews ADD COLUMN resource_ids JSON;

ALTER TABLE student_interviews ADD COLUMN status VARCHAR(30);

ALTER TABLE student_interviews ADD COLUMN interviewer_id UUID;

ALTER TABLE student_interviews ADD FOREIGN KEY (interviewer_id) REFERENCES users (id);

ALTER TABLE student_interviews ADD COLUMN calendar_event_id UUID;

ALTER TABLE student_interviews ADD FOREIGN KEY (calendar_event_id) REFERENCES calendar_events (id);

CREATE INDEX ix_interview_student_schedule ON student_interviews (institution_id, student_id, scheduled_at);

ALTER TABLE student_offers ADD COLUMN status VARCHAR(30);

ALTER TABLE student_offers ADD COLUMN offered_location VARCHAR(200);

ALTER TABLE student_offers ADD COLUMN fixed_compensation NUMERIC(14, 2);

ALTER TABLE student_offers ADD COLUMN variable_compensation NUMERIC(14, 2);

ALTER TABLE student_offers ADD COLUMN joining_bonus NUMERIC(14, 2);

ALTER TABLE student_offers ADD COLUMN benefits TEXT;

ALTER TABLE student_offers ADD COLUMN service_agreement TEXT;

ALTER TABLE student_offers ADD COLUMN joining_date DATE;

ALTER TABLE student_offers ADD COLUMN acceptance_deadline TIMESTAMP WITH TIME ZONE;

ALTER TABLE student_offers ADD COLUMN authorized_notes TEXT;

ALTER TABLE student_offers ADD COLUMN created_by UUID;

ALTER TABLE student_offers ADD FOREIGN KEY (created_by) REFERENCES users (id);

ALTER TABLE student_offers ADD COLUMN approved_by UUID;

ALTER TABLE student_offers ADD FOREIGN KEY (approved_by) REFERENCES users (id);

ALTER TABLE student_offers ADD COLUMN released_by UUID;

ALTER TABLE student_offers ADD FOREIGN KEY (released_by) REFERENCES users (id);

CREATE INDEX ix_offer_student_status ON student_offers (institution_id, student_id, status);

ALTER TABLE interview_attendance ADD COLUMN record_version INTEGER;

ALTER TABLE interview_attendance ADD COLUMN recorded_by UUID;

ALTER TABLE interview_attendance ADD FOREIGN KEY (recorded_by) REFERENCES users (id);

CREATE TABLE interview_attendance_events (
	interview_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	previous_status VARCHAR(30), 
	status VARCHAR(30) NOT NULL, 
	reason TEXT, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(interview_id) REFERENCES student_interviews (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_interview_attendance_events_institution_id ON interview_attendance_events (institution_id);

CREATE INDEX ix_interview_attendance_events_interview_id ON interview_attendance_events (interview_id);

CREATE TABLE interview_checkin_tokens (
	interview_id UUID NOT NULL, 
	student_id UUID NOT NULL, 
	nonce_hash VARCHAR(64) NOT NULL, 
	expires_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	used_at TIMESTAMP WITH TIME ZONE, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(interview_id) REFERENCES student_interviews (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	UNIQUE (nonce_hash), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_interview_checkin_tokens_institution_id ON interview_checkin_tokens (institution_id);

CREATE TABLE interview_evaluations (
	interview_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	scores JSON NOT NULL, 
	total_score NUMERIC(8, 3) NOT NULL, 
	factual_notes TEXT, 
	confidential_comments TEXT, 
	recommendation VARCHAR(30) NOT NULL, 
	comments_released BOOLEAN NOT NULL, 
	supersedes_id UUID, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(interview_id) REFERENCES student_interviews (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(supersedes_id) REFERENCES interview_evaluations (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_interview_evaluations_interview_id ON interview_evaluations (interview_id);

CREATE INDEX ix_interview_evaluations_institution_id ON interview_evaluations (institution_id);

CREATE TABLE interview_schedule_events (
	interview_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	before_values JSON NOT NULL, 
	after_values JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(interview_id) REFERENCES student_interviews (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_interview_schedule_events_interview_id ON interview_schedule_events (interview_id);

CREATE INDEX ix_interview_schedule_events_institution_id ON interview_schedule_events (institution_id);

CREATE TABLE offer_letters (
	offer_id UUID NOT NULL, 
	version INTEGER NOT NULL, 
	filename VARCHAR(200) NOT NULL, 
	storage_key VARCHAR(100) NOT NULL, 
	checksum VARCHAR(64) NOT NULL, 
	size_bytes INTEGER NOT NULL, 
	uploaded_by UUID NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (offer_id, version), 
	FOREIGN KEY(offer_id) REFERENCES student_offers (id), 
	FOREIGN KEY(uploaded_by) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_offer_letters_institution_id ON offer_letters (institution_id);

CREATE INDEX ix_offer_letters_offer_id ON offer_letters (offer_id);

CREATE TABLE offer_status_events (
	offer_id UUID NOT NULL, 
	actor_id UUID NOT NULL, 
	previous_status VARCHAR(30), 
	status VARCHAR(30) NOT NULL, 
	detail JSON NOT NULL, 
	institution_id UUID NOT NULL, 
	id UUID NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(offer_id) REFERENCES student_offers (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_offer_status_events_institution_id ON offer_status_events (institution_id);

CREATE INDEX ix_offer_status_events_offer_id ON offer_status_events (offer_id);

ALTER TABLE student_assessments ADD COLUMN interview_id UUID;

ALTER TABLE student_assessments ADD FOREIGN KEY (interview_id) REFERENCES student_interviews (id);

ALTER TABLE student_assessments ADD COLUMN round_id UUID;

ALTER TABLE student_assessments ADD FOREIGN KEY (round_id) REFERENCES interview_rounds (id);

ALTER TABLE student_assessments ADD COLUMN result VARCHAR(30);

ALTER TABLE interview_rounds ADD CONSTRAINT uq_round_sequence UNIQUE (job_role_id, sequence);

UPDATE recruitment_drives SET eligible_batch_ids='[]' WHERE eligible_batch_ids IS NULL;

UPDATE interview_rounds SET assessment_type='technical_interview',duration_minutes=60,maximum_score=100,passing_score=50,rubric='[]',record_version=1,status='planned' WHERE record_version IS NULL;

UPDATE student_interviews SET ends_at=scheduled_at + interval '60 minutes',resource_ids='[]',status='scheduled',record_version=1 WHERE status IS NULL;

UPDATE interview_attendance SET record_version=1 WHERE record_version IS NULL;

UPDATE student_offers SET status='draft',record_version=1,fixed_compensation=annual_ctc,variable_compensation=0,joining_bonus=0 WHERE status IS NULL;
