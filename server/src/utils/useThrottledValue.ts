import { useEffect, useRef, useState } from 'react';

/**
 * The latest [value], but changing at most once every [ms]. Use it for work
 * that follows a stream, such as a map built from every console line.
 */
export const useThrottledValue = <T,>(value: T, ms: number): T => {
  const [throttled, setThrottled] = useState(value);
  const lastRun = useRef(0);

  useEffect(() => {
    const wait = ms - (Date.now() - lastRun.current);
    if (wait <= 0) {
      lastRun.current = Date.now();
      setThrottled(value);
      return undefined;
    }
    const timer = window.setTimeout(() => {
      lastRun.current = Date.now();
      setThrottled(value);
    }, wait);
    return () => window.clearTimeout(timer);
  }, [value, ms]);

  return throttled;
};
