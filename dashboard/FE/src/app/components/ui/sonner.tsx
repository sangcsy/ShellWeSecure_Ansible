import { Toaster as Sonner, type ToasterProps } from "sonner";

const Toaster = (props: ToasterProps) => {
  return (
    <Sonner
      theme="system"
      richColors
      duration={3000}
      className="toaster group"
      {...props}
    />
  );
};

export { Toaster };
