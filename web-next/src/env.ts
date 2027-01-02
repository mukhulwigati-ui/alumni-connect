import { defineEnvVars } from '@sveltejs/kit/env';
export const variables = defineEnvVars({
 FAM_PREVIEW_SUPABASE_URL: {schema: (value) => value ?? ''},
 FAM_PREVIEW_SUPABASE_KEY: {schema: (value) => value ?? ''}
});
