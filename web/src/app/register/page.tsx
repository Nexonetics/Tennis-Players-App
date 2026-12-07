import type { Metadata } from 'next';
import Link from 'next/link';
import { AuthCard } from '@/components/auth/AuthShell';
import { RegisterForm } from '@/components/auth/RegisterForm';

export const metadata: Metadata = { title: 'Create Account · SportsSearch' };

export default function RegisterPage() {
  return (
    <AuthCard
      title={<>Create <span className="text-[#FA2E72]">Account</span></>}
      subtitle="Join SportsSearch and get started"
      footer={
        <>
          Already have an account?{' '}
          <Link href="/login" className="font-semibold text-[#FA2E72] hover:text-[#E02263] rounded">
            Login
          </Link>
        </>
      }
    >
      <RegisterForm />
    </AuthCard>
  );
}
