-- ⚠️ WIPE OUT CONFLICTING OLD TABLES IF THEY EXIST TO PREVENT CONSTRAINTS OR GENERATED COLUMN ERRORS:
DROP TABLE IF EXISTS public.audit_trails CASCADE;
DROP TABLE IF EXISTS public.settings CASCADE;
DROP TABLE IF EXISTS public.document_versions CASCADE;
DROP TABLE IF EXISTS public.activity_logs CASCADE;
DROP TABLE IF EXISTS public.task_comments CASCADE;
DROP TABLE IF EXISTS public.tasks CASCADE;
DROP TABLE IF EXISTS public.notification_logs CASCADE;
DROP TABLE IF EXISTS public.notifications CASCADE;
DROP TABLE IF EXISTS public.renewals CASCADE;
DROP TABLE IF EXISTS public.documents CASCADE;
DROP TABLE IF EXISTS public.document_types CASCADE;
DROP TABLE IF EXISTS public.employees CASCADE;
DROP TABLE IF EXISTS public.users CASCADE;
DROP TABLE IF EXISTS public.roles CASCADE;
DROP TABLE IF EXISTS public.companies CASCADE;

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- 1. Create table companies (المنشآت)
CREATE TABLE IF NOT EXISTS public.companies (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_name VARCHAR(255) NOT NULL,
    commercial_registration VARCHAR(50) UNIQUE NOT NULL,
    tax_number VARCHAR(50) NULL,
    city VARCHAR(100) NOT NULL,
    address TEXT NULL,
    phone VARCHAR(30) NULL,
    email VARCHAR(150) NULL,
    logo_url TEXT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 2. Create table roles (الأدوار والصلاحيات للـ SaaS RBAC)
CREATE TABLE IF NOT EXISTS public.roles (
    id VARCHAR(50) PRIMARY KEY,
    role_name VARCHAR(100) NOT NULL,
    permissions JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Create table users (المستخدمين والمشتركين)
CREATE TABLE IF NOT EXISTS public.users (
    id UUID PRIMARY KEY REFERENCES auth.users ON DELETE CASCADE,
    company_id UUID NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
    full_name VARCHAR(200) NOT NULL,
    email VARCHAR(150) UNIQUE NOT NULL,
    phone VARCHAR(30) NULL,
    role_id VARCHAR(50) NOT NULL DEFAULT 'employee' REFERENCES public.roles(id) ON DELETE RESTRICT,
    avatar TEXT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    last_login TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Create table employees (الموظفين والأرقام الحكومية)
CREATE TABLE IF NOT EXISTS public.employees (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
    full_name VARCHAR(255) NOT NULL,
    nationality VARCHAR(100) NOT NULL,
    iqama_number VARCHAR(50) UNIQUE NULL,
    passport_number VARCHAR(50) NULL,
    profession VARCHAR(150) NULL,
    phone VARCHAR(30) NULL,
    email VARCHAR(150) NULL,
    hire_date DATE NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    tags TEXT[] NOT NULL DEFAULT '{}'::text[],
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Create table document_types (أنواع المصنفات التنبيهية)
CREATE TABLE IF NOT EXISTS public.document_types (
    id VARCHAR(50) PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    code VARCHAR(10) NOT NULL,
    color VARCHAR(30) NULL,
    icon VARCHAR(50) NULL,
    expiry_rules JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 6. Create table documents (الجدول الموحد للوثائق والرخص والإقامات)
CREATE TABLE IF NOT EXISTS public.documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
    employee_id UUID NULL REFERENCES public.employees(id) ON DELETE SET NULL,
    document_type_id VARCHAR(50) NOT NULL REFERENCES public.document_types(id) ON DELETE RESTRICT,
    title VARCHAR(255) NOT NULL,
    document_number VARCHAR(100) NOT NULL,
    issue_date DATE NOT NULL,
    expiry_date DATE NOT NULL,
    remaining_days INTEGER DEFAULT 0,
    status VARCHAR(50) NOT NULL DEFAULT 'Active',
    priority VARCHAR(30) NOT NULL DEFAULT 'Medium',
    notes TEXT NULL,
    file_url TEXT NULL,
    qr_code TEXT NULL,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    updated_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 7. Create table renewals (سجل حركات ومعالجة وتخزين الدفع)
CREATE TABLE IF NOT EXISTS public.renewals (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    document_id UUID NOT NULL REFERENCES public.documents(id) ON DELETE CASCADE,
    old_expiry_date DATE NOT NULL,
    new_expiry_date DATE NOT NULL,
    renewed_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    renewal_notes TEXT NULL,
    attachment_url TEXT NULL,
    renewed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 8. Create table notifications (الإشعارات والرسائل التنبيهية للمدراء)
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    document_id UUID NULL REFERENCES public.documents(id) ON DELETE SET NULL,
    type VARCHAR(30) NOT NULL DEFAULT 'info',
    title VARCHAR(255) NOT NULL,
    message TEXT NOT NULL,
    priority VARCHAR(30) NOT NULL DEFAULT 'Low',
    is_read BOOLEAN NOT NULL DEFAULT false,
    channel VARCHAR(50) NOT NULL DEFAULT 'in_app',
    sent_status VARCHAR(50) NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 9. Create table notification_logs (أرشيف تتبع قنوات الإرسال الموحدة)
CREATE TABLE IF NOT EXISTS public.notification_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id UUID NOT NULL REFERENCES public.notifications(id) ON DELETE CASCADE,
    channel VARCHAR(50) NOT NULL,
    status VARCHAR(50) NOT NULL,
    sent_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    retry_count INTEGER NOT NULL DEFAULT 0,
    error_message TEXT NULL
);

-- 10. Create table tasks (مهام وحركات معالجة الامتثال التأسيسية)
CREATE TABLE IF NOT EXISTS public.tasks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
    document_id UUID NOT NULL REFERENCES public.documents(id) ON DELETE CASCADE,
    assigned_to UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    title VARCHAR(255) NOT NULL,
    description TEXT NULL,
    priority VARCHAR(30) NOT NULL DEFAULT 'Medium',
    due_date DATE NOT NULL,
    status VARCHAR(50) NOT NULL DEFAULT 'Pending',
    google_calendar_event_id VARCHAR(255) NULL,
    is_synced_to_calendar BOOLEAN NOT NULL DEFAULT false,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 11. Create table task_comments (تعليقات المندوبين لحل تمديدات قوى وبلدي)
CREATE TABLE IF NOT EXISTS public.task_comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    task_id UUID NOT NULL REFERENCES public.tasks(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    comment TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 12. Create table activity_logs (سجل العمليات وتحويلات شواهد الدخول للامتثال)
CREATE TABLE IF NOT EXISTS public.activity_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    action VARCHAR(255) NOT NULL,
    entity_type VARCHAR(100) NULL,
    entity_id VARCHAR(100) NULL,
    old_values JSONB NULL,
    new_values JSONB NULL,
    ip_address VARCHAR(50) NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 13. Create table document_versions (نسخ وأرشيف تمديدات البي دي اف)
CREATE TABLE IF NOT EXISTS public.document_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    document_id UUID NOT NULL REFERENCES public.documents(id) ON DELETE CASCADE,
    version_number INTEGER NOT NULL,
    file_url TEXT NOT NULL,
    uploaded_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 14. Create table settings (إعدادات المنشأة وتكامل الاتصال مع تيليجرام وواتساب)
CREATE TABLE IF NOT EXISTS public.settings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID UNIQUE NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
    notification_settings JSONB NOT NULL DEFAULT '{"email": true, "whatsapp": true, "telegram": false}'::jsonb,
    email_settings JSONB NULL,
    whatsapp_settings JSONB NULL,
    theme_settings JSONB NOT NULL DEFAULT '{"primary": "#DFBD69", "mode": "dark"}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 15. Create table audit_trails (سجل رقابة المخدم التلقائي ضد تزوير البيانات)
CREATE TABLE IF NOT EXISTS public.audit_trails (
    id BIGSERIAL PRIMARY KEY,
    table_name VARCHAR(100) NOT NULL,
    record_id VARCHAR(100) NOT NULL,
    action_type VARCHAR(30) NOT NULL,
    performed_by VARCHAR(150) NOT NULL DEFAULT 'db_system',
    changes JSONB NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Enable RLS on all relational tables
ALTER TABLE public.companies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.renewals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.task_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.activity_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_trails ENABLE ROW LEVEL SECURITY;

-- SECURITY DEFINER HELPER TO BYPASS RLS RECURSION
CREATE OR REPLACE FUNCTION public.get_current_user_company_id()
RETURNS UUID 
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  RETURN (SELECT company_id FROM public.users WHERE id = auth.uid());
END;
$$ LANGUAGE plpgsql;

-- MULTI-TENANT ISOLATION POLICIES
DROP POLICY IF EXISTS co_tenant_isolation_policy ON public.companies;
CREATE POLICY co_tenant_isolation_policy ON public.companies
    FOR ALL USING (id = public.get_current_user_company_id());

DROP POLICY IF EXISTS users_tenant_isolation_policy ON public.users;
CREATE POLICY users_tenant_isolation_policy ON public.users
    FOR ALL USING (company_id = public.get_current_user_company_id());

DROP POLICY IF EXISTS employees_tenant_isolation_policy ON public.employees;
CREATE POLICY employees_tenant_isolation_policy ON public.employees
    FOR ALL USING (company_id = public.get_current_user_company_id());

DROP POLICY IF EXISTS documents_tenant_isolation_policy ON public.documents;
CREATE POLICY documents_tenant_isolation_policy ON public.documents
    FOR ALL USING (company_id = public.get_current_user_company_id());

DROP POLICY IF EXISTS renewals_tenant_isolation_policy ON public.renewals;
CREATE POLICY renewals_tenant_isolation_policy ON public.renewals
    FOR ALL USING (document_id IN (
        SELECT id FROM public.documents WHERE company_id = public.get_current_user_company_id()
    ));

DROP POLICY IF EXISTS notifications_tenant_isolation_policy ON public.notifications;
CREATE POLICY notifications_tenant_isolation_policy ON public.notifications
    FOR ALL USING (user_id = auth.uid());

DROP POLICY IF EXISTS tasks_tenant_isolation_policy ON public.tasks;
CREATE POLICY tasks_tenant_isolation_policy ON public.tasks
    FOR ALL USING (company_id = public.get_current_user_company_id());

DROP POLICY IF EXISTS versions_tenant_isolation ON public.document_versions;
CREATE POLICY versions_tenant_isolation ON public.document_versions 
    FOR ALL TO authenticated USING (document_id IN (SELECT id FROM documents WHERE company_id = public.get_current_user_company_id()));

-- PL/PGSQL TRIGGERS & AUTOMATION FUNCTIONS
CREATE OR REPLACE FUNCTION public.calculate_remaining_days()
RETURNS TRIGGER AS $$
BEGIN
    NEW.remaining_days := NEW.expiry_date - CURRENT_DATE;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION public.update_document_status()
RETURNS TRIGGER AS $$
BEGIN
    NEW.remaining_days := NEW.expiry_date - CURRENT_DATE;
    
    IF NEW.remaining_days <= 0 THEN
        NEW.status := 'Expired';
        NEW.priority := 'Critical';
    ELSIF NEW.remaining_days <= 30 THEN
        NEW.status := 'Expiring Soon';
        NEW.priority := 'High';
    ELSE
        NEW.status := 'Active';
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_update_document_status ON public.documents;
CREATE TRIGGER trg_update_document_status
    BEFORE INSERT OR UPDATE OF expiry_date ON public.documents
    FOR EACH ROW
    EXECUTE FUNCTION public.update_document_status();

CREATE OR REPLACE FUNCTION public.create_expiry_notification()
RETURNS TRIGGER AS $$
DECLARE
    v_user_record RECORD;
BEGIN
    IF NEW.remaining_days <= 30 AND (OLD.remaining_days > 30 OR OLD.remaining_days IS NULL) THEN
        -- Loop through target company managers or operators
        FOR v_user_record IN 
            SELECT id FROM public.users WHERE company_id = NEW.company_id AND status = 'active'
        LOOP
            INSERT INTO public.notifications (user_id, document_id, type, title, message, priority, channel, sent_status)
            VALUES (
                v_user_record.id,
                NEW.id,
                'warning',
                'تنبيه انتهاء وثيقة: ' || NEW.title,
                'نود الإفادة بأن المستند رقم ' || NEW.document_number || ' قارب على الانتهاء والمتبقي ' || NEW.remaining_days || ' يوماً فقط.',
                'High',
                'all',
                'pending'
            );
        END LOOP;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_create_expiry_notification ON public.documents;
CREATE TRIGGER trg_create_expiry_notification
    AFTER INSERT OR UPDATE ON public.documents
    FOR EACH ROW
    EXECUTE FUNCTION public.create_expiry_notification();

CREATE OR REPLACE FUNCTION public.log_db_audit_trail()
RETURNS TRIGGER AS $$
DECLARE
    v_changed_jsonb JSONB;
BEGIN
    v_changed_jsonb := jsonb_build_object(
        'table', TG_TABLE_NAME,
        'action', TG_OP,
        'old_state', CASE WHEN TG_OP = 'DELETE' OR TG_OP = 'UPDATE' THEN to_jsonb(OLD) ELSE NULL END,
        'new_state', CASE WHEN TG_OP = 'INSERT' OR TG_OP = 'UPDATE' THEN to_jsonb(NEW) ELSE NULL END
    );
    
    INSERT INTO public.audit_trails (table_name, record_id, action_type, performed_by, changes)
    VALUES (
        TG_TABLE_NAME,
        CASE WHEN TG_OP = 'DELETE' THEN OLD.id::varchar ELSE NEW.id::varchar END,
        TG_OP,
        COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::json->>'email', 'db_system'),
        v_changed_jsonb
    );
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_audit_documents ON public.documents;
CREATE TRIGGER trg_audit_documents
    AFTER INSERT OR UPDATE OR DELETE ON public.documents
    FOR EACH ROW EXECUTE FUNCTION public.log_db_audit_trail();
