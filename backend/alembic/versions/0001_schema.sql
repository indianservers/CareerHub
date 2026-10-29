CREATE TABLE institutions (
	name VARCHAR(200) NOT NULL, 
	code VARCHAR(40) NOT NULL, 
	config JSON NOT NULL, 
	editable_fields JSON NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (code)
);

CREATE TABLE permissions (
	name VARCHAR(80) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (name)
);

CREATE TABLE roles (
	name VARCHAR(50) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (name)
);

CREATE TABLE academic_batches (
	name VARCHAR(100) NOT NULL, 
	admission_year INTEGER NOT NULL, 
	graduation_year INTEGER NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_academic_batches_institution_id ON academic_batches (institution_id);

CREATE TABLE companies (
	name VARCHAR(200) NOT NULL, 
	normalized_name VARCHAR(200) NOT NULL, 
	website VARCHAR(300) NOT NULL, 
	industry VARCHAR(100) NOT NULL, 
	status VARCHAR(30) NOT NULL, 
	details JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, normalized_name), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_companies_institution_id ON companies (institution_id);

CREATE TABLE courses (
	name VARCHAR(150) NOT NULL, 
	semesters INTEGER NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	CHECK (semesters BETWEEN 1 AND 20), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_courses_institution_id ON courses (institution_id);

CREATE TABLE departments (
	name VARCHAR(150) NOT NULL, 
	code VARCHAR(30) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, code), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_departments_institution_id ON departments (institution_id);

CREATE TABLE role_permissions (
	role_id VARCHAR(36) NOT NULL, 
	permission_id VARCHAR(36) NOT NULL, 
	PRIMARY KEY (role_id, permission_id), 
	FOREIGN KEY(role_id) REFERENCES roles (id), 
	FOREIGN KEY(permission_id) REFERENCES permissions (id)
);

CREATE TABLE users (
	email VARCHAR(254) NOT NULL, 
	name VARCHAR(150) NOT NULL, 
	password_hash VARCHAR(300) NOT NULL, 
	active BOOLEAN NOT NULL, 
	failures INTEGER NOT NULL, 
	locked_until TIMESTAMP WITH TIME ZONE, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (email), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_users_institution_id ON users (institution_id);

CREATE TABLE audit_logs (
	actor_id VARCHAR(36) NOT NULL, 
	action VARCHAR(80) NOT NULL, 
	entity VARCHAR(80) NOT NULL, 
	entity_id VARCHAR(36) NOT NULL, 
	correlation_id VARCHAR(36) NOT NULL, 
	summary JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(actor_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_audit_logs_institution_id ON audit_logs (institution_id);

CREATE TABLE company_hr_contacts (
	company_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_hr_contacts_company_id ON company_hr_contacts (company_id);

CREATE INDEX ix_company_hr_contacts_institution_id ON company_hr_contacts (institution_id);

CREATE TABLE company_locations (
	company_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_locations_institution_id ON company_locations (institution_id);

CREATE INDEX ix_company_locations_company_id ON company_locations (company_id);

CREATE TABLE company_notes (
	company_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_notes_institution_id ON company_notes (institution_id);

CREATE INDEX ix_company_notes_company_id ON company_notes (company_id);

CREATE TABLE company_relationship_history (
	company_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_company_relationship_history_company_id ON company_relationship_history (company_id);

CREATE INDEX ix_company_relationship_history_institution_id ON company_relationship_history (institution_id);

CREATE TABLE filter_presets (
	user_id VARCHAR(36) NOT NULL, 
	name VARCHAR(100) NOT NULL, 
	filters JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(user_id) REFERENCES users (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_filter_presets_institution_id ON filter_presets (institution_id);

CREATE TABLE refresh_sessions (
	user_id VARCHAR(36) NOT NULL, 
	digest VARCHAR(64) NOT NULL, 
	family VARCHAR(36) NOT NULL, 
	expires TIMESTAMP WITH TIME ZONE NOT NULL, 
	revoked BOOLEAN NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(user_id) REFERENCES users (id), 
	UNIQUE (digest)
);

CREATE INDEX ix_refresh_sessions_user_id ON refresh_sessions (user_id);

CREATE INDEX ix_refresh_sessions_family ON refresh_sessions (family);

CREATE TABLE students (
	user_id VARCHAR(36), 
	full_name VARCHAR(150) NOT NULL, 
	roll_number VARCHAR(60) NOT NULL, 
	registration_number VARCHAR(60) NOT NULL, 
	department_id VARCHAR(36), 
	course_id VARCHAR(36), 
	batch_id VARCHAR(36), 
	status VARCHAR(30) NOT NULL, 
	identity JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (institution_id, roll_number), 
	UNIQUE (institution_id, registration_number), 
	UNIQUE (user_id), 
	FOREIGN KEY(user_id) REFERENCES users (id), 
	FOREIGN KEY(department_id) REFERENCES departments (id), 
	FOREIGN KEY(course_id) REFERENCES courses (id), 
	FOREIGN KEY(batch_id) REFERENCES academic_batches (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_students_institution_id ON students (institution_id);

CREATE INDEX ix_students_full_name ON students (full_name);

CREATE TABLE user_role_assignments (
	user_id VARCHAR(36) NOT NULL, 
	role_id VARCHAR(36) NOT NULL, 
	PRIMARY KEY (user_id, role_id), 
	FOREIGN KEY(user_id) REFERENCES users (id), 
	FOREIGN KEY(role_id) REFERENCES roles (id)
);

CREATE TABLE placement_events (
	student_id VARCHAR(36) NOT NULL, 
	company_id VARCHAR(36) NOT NULL, 
	kind VARCHAR(40) NOT NULL, 
	status VARCHAR(40) NOT NULL, 
	details JSON NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(company_id) REFERENCES companies (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_placement_events_student_id ON placement_events (student_id);

CREATE INDEX ix_placement_events_institution_id ON placement_events (institution_id);

CREATE TABLE student_academic_qualifications (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_academic_qualifications_institution_id ON student_academic_qualifications (institution_id);

CREATE INDEX ix_student_academic_qualifications_student_id ON student_academic_qualifications (student_id);

CREATE TABLE student_addresses (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_addresses_institution_id ON student_addresses (institution_id);

CREATE INDEX ix_student_addresses_student_id ON student_addresses (student_id);

CREATE TABLE student_backlogs (
	student_id VARCHAR(36) NOT NULL, 
	subject VARCHAR(160) NOT NULL, 
	semester INTEGER NOT NULL, 
	cleared_at TIMESTAMP WITH TIME ZONE, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_backlogs_institution_id ON student_backlogs (institution_id);

CREATE INDEX ix_student_backlogs_student_id ON student_backlogs (student_id);

CREATE TABLE student_certifications (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_certifications_student_id ON student_certifications (student_id);

CREATE INDEX ix_student_certifications_institution_id ON student_certifications (institution_id);

CREATE TABLE student_contacts (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_contacts_student_id ON student_contacts (student_id);

CREATE INDEX ix_student_contacts_institution_id ON student_contacts (institution_id);

CREATE TABLE student_documents (
	student_id VARCHAR(36) NOT NULL, 
	filename VARCHAR(200) NOT NULL, 
	storage_key VARCHAR(80) NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_documents_institution_id ON student_documents (institution_id);

CREATE TABLE student_guardians (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_guardians_institution_id ON student_guardians (institution_id);

CREATE INDEX ix_student_guardians_student_id ON student_guardians (student_id);

CREATE TABLE student_internships (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_internships_student_id ON student_internships (student_id);

CREATE INDEX ix_student_internships_institution_id ON student_internships (institution_id);

CREATE TABLE student_projects (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_projects_student_id ON student_projects (student_id);

CREATE INDEX ix_student_projects_institution_id ON student_projects (institution_id);

CREATE TABLE student_semesters (
	student_id VARCHAR(36) NOT NULL, 
	number INTEGER NOT NULL, 
	sgpa NUMERIC(5, 2), 
	cgpa NUMERIC(5, 2), 
	total_credits INTEGER NOT NULL, 
	earned_credits INTEGER NOT NULL, 
	academic_year VARCHAR(20) NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	UNIQUE (student_id, number), 
	CHECK (number BETWEEN 1 AND 20), 
	CHECK (sgpa IS NULL OR sgpa BETWEEN 0 AND 10), 
	CHECK (cgpa IS NULL OR cgpa BETWEEN 0 AND 10), 
	CHECK (earned_credits >= 0 AND total_credits >= earned_credits), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_semesters_student_id ON student_semesters (student_id);

CREATE INDEX ix_student_semesters_institution_id ON student_semesters (institution_id);

CREATE TABLE student_skills (
	student_id VARCHAR(36) NOT NULL, 
	data JSON NOT NULL, 
	verification VARCHAR(20) NOT NULL, 
	institution_id VARCHAR(36) NOT NULL, 
	id VARCHAR(36) NOT NULL, 
	created_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	updated_at TIMESTAMP WITH TIME ZONE NOT NULL, 
	PRIMARY KEY (id), 
	FOREIGN KEY(student_id) REFERENCES students (id), 
	FOREIGN KEY(institution_id) REFERENCES institutions (id)
);

CREATE INDEX ix_student_skills_student_id ON student_skills (student_id);

CREATE INDEX ix_student_skills_institution_id ON student_skills (institution_id);