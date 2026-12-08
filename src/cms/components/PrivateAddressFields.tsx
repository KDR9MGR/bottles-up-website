import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select';
import { Switch } from '@/components/ui/switch';
import type { PrivateAddressForm } from '@/lib/eventLocation';
import DateTimePicker from './DateTimePicker';

/** The private address of one event: on or off, the address, and when ticket holders see it. */
const PrivateAddressFields = ({ value, onChange }: { value: PrivateAddressForm; onChange: (value: PrivateAddressForm) => void }) => {
  const set = (patch: Partial<PrivateAddressForm>) => onChange({ ...value, ...patch });

  return (
    <div className="space-y-3 rounded-lg border border-gray-800 p-4">
      <div className="flex items-center justify-between gap-4">
        <div>
          <Label htmlFor="private-address-switch">Private address</Label>
          <p className="text-xs text-gray-500">
            Only ticket holders see the address, from the time you choose. The venue name stays public, so do not put the address in it.
          </p>
        </div>
        <Switch id="private-address-switch" checked={value.private} onCheckedChange={(on) => set({ private: on })} />
      </div>

      {value.private && (
        <>
          <div className="space-y-2">
            <Label htmlFor="private-address">Address ticket holders will see</Label>
            <Input id="private-address" maxLength={200} value={value.address} onChange={(e) => set({ address: e.target.value })} />
          </div>
          <div className="grid grid-cols-2 gap-4">
            <div className="space-y-2">
              <Label>They see it</Label>
              <Select value={value.mode} onValueChange={(v) => set({ mode: v as PrivateAddressForm['mode'] })}>
                <SelectTrigger aria-label="They see it">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="hours">Hours before the start</SelectItem>
                  <SelectItem value="time">From a set time</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <div className="space-y-2">
              {value.mode === 'hours' ? (
                <>
                  <Label htmlFor="private-hours">Hours before</Label>
                  <Input id="private-hours" type="number" min={1} max={168} value={value.hours} onChange={(e) => set({ hours: e.target.value })} />
                </>
              ) : (
                <>
                  <Label>Set time</Label>
                  <DateTimePicker value={value.revealAt} onChange={(v) => set({ revealAt: v })} placeholder="Select date & time" />
                </>
              )}
            </div>
          </div>
        </>
      )}
    </div>
  );
};

export default PrivateAddressFields;
