import type { Metadata } from 'next';
import Link from 'next/link';
import { AuthCard } from '@/components/auth/AuthShell';
import { LoginForm } from '@/components/auth/LoginForm';

export const metadata: Metadata = { title: 'Login · SportsSearch' };

export default function LoginPage() {
  return (
    <AuthCard
      title={<>Welcome <span className="text-[#FA2E72]">Back!</span></>}
      subtitle="Sign in to continue exploring sports"
      footer={
        <>
          Don&apos;t have an account?{' '}
          <Link href="/register" className="font-semibold text-[#FA2E72] hover:text-[#E02263] rounded">
            Register
          </Link>
        </>
      }
    >
      <LoginForm />
    </AuthCard>
  );
}
