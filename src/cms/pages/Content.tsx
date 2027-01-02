import { useEffect, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Textarea } from '@/components/ui/textarea';
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { useToast } from '@/hooks/use-toast';
import { supabase } from '@/lib/supabase';
import { logAudit } from '@/lib/auditLog';
import { SITE_CONTENT_DEFAULTS, type SiteContent } from '@/lib/siteContentDefaults';
import { asLines, badLines, BUSINESS_DEFAULTS, type BusinessPageText } from '@/lib/businessPage';

const BUSINESS_LISTS = [
  { key: 'steps', label: 'Getting started (one per line: Title | Text)', parts: 2 },
  { key: 'flow', label: 'How a booking moves (one per line: Title | Text)', parts: 2 },
  { key: 'roles', label: 'The team (one per line: Role | What they do | How they join)', parts: 3 },
] as const;

const CmsContent = () => {
  const { toast } = useToast();
  const [form, setForm] = useState<SiteContent>(SITE_CONTENT_DEFAULTS);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    supabase
      .from('site_content')
      .select('*')
      .eq('id', 1)
      .maybeSingle()
      .then(({ data }) => {
        if (data) setForm(data);
        setLoading(false);
      });
  }, []);

  const field = (key: Exclude<keyof SiteContent, 'business_page'>) => ({
    value: form[key] ?? '',
    onChange: (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
      setForm((prev) => ({ ...prev, [key]: e.target.value })),
  });

  // Only there once the database has the column; saving never sends it before that.
  const hasBusinessPage = 'business_page' in form && form.business_page !== undefined;
  const business = (form.business_page ?? {}) as BusinessPageText;
  const businessField = (key: keyof BusinessPageText) => ({
    id: `business-${key}`,
    value: business[key] ?? '',
    onChange: (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
      setForm((prev) => ({ ...prev, business_page: { ...((prev.business_page ?? {}) as BusinessPageText), [key]: e.target.value } })),
  });

  const handleSave = async () => {
    setSaving(true);
    const { id, updated_at, ...updates } = form;
    const { error } = await supabase.from('site_content').update(updates).eq('id', 1);
    setSaving(false);

    if (error) {
      toast({ title: 'Failed to save', description: error.message, variant: 'destructive' });
    } else {
      toast({ title: 'Site content saved' });
      logAudit({ action: 'site_content.updated', entityType: 'site_content', entityId: '1' });
    }
  };

  if (loading) {
    return <div className="text-gray-400">Loading...</div>;
  }

  return (
    <div className="max-w-2xl space-y-6">
      <h1 className="text-2xl font-bold text-white">Site Content</h1>

      <Card className="border-gray-800 bg-gray-900/50">
        <CardHeader>
          <CardTitle className="text-white">Contact Info</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="space-y-2">
            <Label className="text-gray-300">Contact Email</Label>
            <Input {...field('contact_email')} type="email" />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">Contact Phone</Label>
            <Input {...field('contact_phone')} />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">Address</Label>
            <Input {...field('address')} />
          </div>
        </CardContent>
      </Card>

      <Card className="border-gray-800 bg-gray-900/50">
        <CardHeader>
          <CardTitle className="text-white">Social Links</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="space-y-2">
            <Label className="text-gray-300">Instagram</Label>
            <Input {...field('social_instagram')} placeholder="https://instagram.com/..." />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">Twitter / X</Label>
            <Input {...field('social_twitter')} placeholder="https://twitter.com/..." />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">Facebook</Label>
            <Input {...field('social_facebook')} placeholder="https://facebook.com/..." />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">LinkedIn</Label>
            <Input {...field('social_linkedin')} placeholder="https://linkedin.com/company/..." />
          </div>
        </CardContent>
      </Card>

      <Card className="border-gray-800 bg-gray-900/50">
        <CardHeader>
          <CardTitle className="text-white">Copy</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="space-y-2">
            <Label className="text-gray-300">Footer Tagline</Label>
            <Textarea {...field('footer_tagline')} rows={3} />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">Hero Headline (optional override)</Label>
            <Input {...field('hero_headline')} />
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">Hero Subtext (optional override)</Label>
            <Textarea {...field('hero_subtext')} rows={3} />
          </div>
        </CardContent>
      </Card>

      <Card className="border-gray-800 bg-gray-900/50">
        <CardHeader>
          <CardTitle className="text-white">For Business page</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          {hasBusinessPage ? (
            <>
              <p className="text-xs text-gray-500">Anything left empty keeps the page's own wording, shown in grey.</p>
              <div className="space-y-2">
                <Label htmlFor="business-headline" className="text-gray-300">Headline</Label>
                <Input {...businessField('headline')} placeholder={BUSINESS_DEFAULTS.headline} />
              </div>
              <div className="space-y-2">
                <Label htmlFor="business-intro" className="text-gray-300">Introduction</Label>
                <Textarea {...businessField('intro')} rows={3} placeholder={BUSINESS_DEFAULTS.intro} />
              </div>
              {BUSINESS_LISTS.map(({ key, label, parts }) => {
                const skipped = badLines(business[key], parts);
                return (
                  <div key={key} className="space-y-2">
                    <Label htmlFor={`business-${key}`} className="text-gray-300">{label}</Label>
                    <Textarea {...businessField(key)} rows={5} placeholder={asLines(BUSINESS_DEFAULTS[key])} />
                    {skipped > 0 && (
                      <p className="text-xs text-amber-400">{skipped === 1 ? '1 line is' : `${skipped} lines are`} not in that form and will not be shown.</p>
                    )}
                  </div>
                );
              })}
            </>
          ) : (
            <p className="text-sm text-gray-400">This needs the latest database update before it can be edited.</p>
          )}
        </CardContent>
      </Card>

      <Card className="border-gray-800 bg-gray-900/50">
        <CardHeader>
          <CardTitle className="text-white">Payments</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="space-y-2">
            <Label className="text-gray-300">Payment Mode</Label>
            <Select
              value={form.payments_mode ?? 'test'}
              onValueChange={(value) => setForm((prev) => ({ ...prev, payments_mode: value as SiteContent['payments_mode'] }))}
            >
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="test">Test</SelectItem>
                <SelectItem value="live">Live</SelectItem>
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-2">
            <Label className="text-gray-300">BottlesUp Fee (%)</Label>
            <Input
              type="number"
              min="0"
              step="0.1"
              value={((form.bottlesup_fee_bps ?? 0) / 100).toString()}
              onChange={(e) =>
                setForm((prev) => ({
                  ...prev,
                  bottlesup_fee_bps: Math.round((parseFloat(e.target.value) || 0) * 100),
                }))
              }
            />
            <p className="text-xs text-gray-500">
              Added to every VIP table deposit + bottle order at checkout, on top of each venue's tax rate.
            </p>
          </div>
        </CardContent>
      </Card>

      <Button
        onClick={handleSave}
        disabled={saving}
        className="bg-gradient-orange text-black font-bold hover:opacity-90"
      >
        {saving ? 'Saving...' : 'Save Changes'}
      </Button>
    </div>
  );
};

export default CmsContent;
