
CREATE TABLE communication_channels (
	channel VARCHAR(20) NOT NULL,
	mode VARCHAR(20) NOT NULL,
	sender VARCHAR(254) NOT NULL,
	enabled BOOLEAN NOT NULL,
	record_version INTEGER NOT NULL,
	institution_id UUID NOT NULL,
	id UUID NOT NULL,
	created_at TIMESTAMP WITH TIME ZONE NOT NULL,
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
	PRIMARY KEY (id),
	UNIQUE (institution_id, channel),
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
)

;
CREATE INDEX ix_communication_channels_institution_id ON communication_channels (institution_id);

CREATE TABLE communication_templates (
	key VARCHAR(80) NOT NULL,
	name VARCHAR(160) NOT NULL,
	channel VARCHAR(20) NOT NULL,
	subject VARCHAR(200) NOT NULL,
	body TEXT NOT NULL,
	provider_template VARCHAR(160),
	language VARCHAR(15) NOT NULL,
	approved BOOLEAN NOT NULL,
	record_version INTEGER NOT NULL,
	institution_id UUID NOT NULL,
	id UUID NOT NULL,
	created_at TIMESTAMP WITH TIME ZONE NOT NULL,
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
	PRIMARY KEY (id),
	UNIQUE (institution_id, key, channel),
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
)

;
CREATE INDEX ix_communication_templates_institution_id ON communication_templates (institution_id);

CREATE TABLE communication_batches (
	actor_id UUID NOT NULL,
	idempotency_key VARCHAR(100) NOT NULL,
	fingerprint VARCHAR(64) NOT NULL,
	channel VARCHAR(20) NOT NULL,
	status VARCHAR(30) NOT NULL,
	audience JSON NOT NULL,
	institution_id UUID NOT NULL,
	id UUID NOT NULL,
	created_at TIMESTAMP WITH TIME ZONE NOT NULL,
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
	PRIMARY KEY (id),
	UNIQUE (institution_id, actor_id, idempotency_key),
	FOREIGN KEY(actor_id) REFERENCES users (id),
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
)

;
CREATE INDEX ix_communication_batches_institution_id ON communication_batches (institution_id);

CREATE TABLE communication_consents (
	student_id UUID NOT NULL,
	channel VARCHAR(20) NOT NULL,
	allowed BOOLEAN NOT NULL,
	source VARCHAR(200) NOT NULL,
	changed_by UUID NOT NULL,
	institution_id UUID NOT NULL,
	id UUID NOT NULL,
	created_at TIMESTAMP WITH TIME ZONE NOT NULL,
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
	PRIMARY KEY (id),
	UNIQUE (institution_id, student_id, channel),
	FOREIGN KEY(student_id) REFERENCES students (id),
	FOREIGN KEY(changed_by) REFERENCES users (id),
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
)

;
CREATE INDEX ix_communication_consents_institution_id ON communication_consents (institution_id);

CREATE TABLE communication_deliveries (
	batch_id UUID,
	event_id UUID,
	student_id UUID NOT NULL,
	user_id UUID,
	channel VARCHAR(20) NOT NULL,
	subject VARCHAR(200) NOT NULL,
	body TEXT NOT NULL,
	category VARCHAR(80) NOT NULL,
	priority VARCHAR(20) NOT NULL,
	status VARCHAR(30) NOT NULL,
	read_at TIMESTAMP WITH TIME ZONE,
	attempts INTEGER NOT NULL,
	next_attempt_at TIMESTAMP WITH TIME ZONE,
	provider_id VARCHAR(200),
	error_code VARCHAR(80),
	institution_id UUID NOT NULL,
	id UUID NOT NULL,
	created_at TIMESTAMP WITH TIME ZONE NOT NULL,
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL,
	PRIMARY KEY (id),
	UNIQUE (event_id, student_id, channel),
	FOREIGN KEY(batch_id) REFERENCES communication_batches (id),
	FOREIGN KEY(event_id) REFERENCES placement_notification_events (id),
	FOREIGN KEY(student_id) REFERENCES students (id),
	FOREIGN KEY(user_id) REFERENCES users (id),
	UNIQUE (provider_id),
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
)

;
CREATE INDEX ix_communication_deliveries_student_id ON communication_deliveries (student_id);
CREATE INDEX ix_delivery_worker ON communication_deliveries (status, next_attempt_at);
CREATE INDEX ix_communication_deliveries_user_id ON communication_deliveries (user_id);
CREATE INDEX ix_communication_deliveries_batch_id ON communication_deliveries (batch_id);
CREATE INDEX ix_communication_deliveries_institution_id ON communication_deliveries (institution_id);
