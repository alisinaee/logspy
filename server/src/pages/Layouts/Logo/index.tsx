import { Link } from 'react-router-dom';
import { BRAND_NAME } from '@/utils/brand';
import markSvg from '@/assets/image/logspy-mark.svg';

export const Logo = () => {
  return (
    <Link
      to="/overview"
      className="flex h-11 min-w-11 items-center gap-2 text-sm font-semibold tracking-tight text-foreground"
    >
      <img src={markSvg} alt="" className="size-6 shrink-0" />
      <span>{BRAND_NAME}</span>
    </Link>
  );
};
