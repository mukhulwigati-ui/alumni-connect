import type { SupabaseClient, User } from '@supabase/supabase-js';
declare global {
 namespace App {
  interface Locals {
   supabase: SupabaseClient | null;
   verifiedUser: () => Promise<User | null>;
  }
 }
}
export {};
