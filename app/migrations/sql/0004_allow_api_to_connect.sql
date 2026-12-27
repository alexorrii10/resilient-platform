-- CloudNativePG removes the permission to connect that PostgreSQL gives to everybody by default.
DO $$ BEGIN
  EXECUTE format('GRANT CONNECT ON DATABASE %I TO api', current_database());
END $$;
