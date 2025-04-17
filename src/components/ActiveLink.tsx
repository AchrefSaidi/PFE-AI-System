"use client";

import Link, { LinkProps } from "next/link";
import { usePathname } from "next/navigation";
import { ReactNode } from "react";

interface ActiveLinkProps extends LinkProps {
  activeClassName: string;
  children: ReactNode;
}

const ActiveLink = ({
  activeClassName,
  children,
  ...props
}: ActiveLinkProps) => {
  const pathname = usePathname();

  const isActive = pathname === props.href;

  return (
    <Link {...props} className={isActive ? activeClassName : undefined}>
      {children}
    </Link>
  );
};

export default ActiveLink;
