# Mobile Map Pins MVP (Expo + Supabase + Mapbox)

This guide walks you through a **step-by-step** MVP build.
We start with **architecture**, then the **database schema**, followed by **auth**, **map rendering**, and **pin creation**.

---

## 0) Architecture Overview (Before Code)

**High-level flow**:

1. **Expo app** handles UI, camera/photo picker, and Mapbox rendering.
2. **Supabase Auth** manages email/password sign-up + sign-in.
3. **Supabase Database** stores pin metadata (location, caption, category, photo URL).
4. **Supabase Storage** stores the actual pin photos.

**Why this architecture?**
- Expo gives fast iteration and native APIs with minimal setup.
- Supabase provides secure, hosted auth + Postgres in one place.
- Mapbox provides performant map rendering and pin layers.

**Data model summary**:
- `profiles` table stores basic user info (optional).
- `pins` table stores each map pin.
- A **storage bucket** (e.g., `pin-photos`) stores the image; `pins.photo_url` points to it.

---

## 1) Database Schema (Start Here)

Run the SQL in `db-init/mvp-schema.sql` in Supabase SQL Editor.
It creates:
- `profiles` table
- `pins` table with PostGIS `geography(point, 4326)`
- RLS policies for read access and owner-only writes

> **Why PostGIS?** It makes distance and radius queries easy later.

---

## 2) Authentication (Supabase Auth)

### 2.1 Create Supabase project & keys
- Create a Supabase project.
- Copy **Project URL** and **anon key** (used in the app).

### 2.2 Create the client

```ts
// app/lib/supabase.ts
import { createClient } from '@supabase/supabase-js';

const supabaseUrl = process.env.EXPO_PUBLIC_SUPABASE_URL ?? '';
const supabaseAnonKey = process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY ?? '';

// Single shared client for the app.
export const supabase = createClient(supabaseUrl, supabaseAnonKey);
```

### 2.3 Auth screen (email/password)

```tsx
// app/screens/AuthScreen.tsx
import React, { useState } from 'react';
import { Alert, Button, StyleSheet, TextInput, View } from 'react-native';
import { supabase } from '../lib/supabase';

export function AuthScreen() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');

  const handleSignUp = async () => {
    const { error } = await supabase.auth.signUp({ email, password });
    if (error) Alert.alert('Sign up failed', error.message);
  };

  const handleSignIn = async () => {
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) Alert.alert('Sign in failed', error.message);
  };

  return (
    <View style={styles.container}>
      <TextInput
        style={styles.input}
        placeholder="Email"
        autoCapitalize="none"
        keyboardType="email-address"
        value={email}
        onChangeText={setEmail}
      />
      <TextInput
        style={styles.input}
        placeholder="Password"
        secureTextEntry
        value={password}
        onChangeText={setPassword}
      />
      <Button title="Sign Up" onPress={handleSignUp} />
      <View style={styles.spacer} />
      <Button title="Sign In" onPress={handleSignIn} />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, justifyContent: 'center', padding: 24 },
  input: { borderWidth: 1, borderColor: '#ccc', marginBottom: 12, padding: 12 },
  spacer: { height: 8 },
});
```

**Decision notes**:
- We keep auth simple for MVP.
- Supabase handles secure session storage internally.

---

## 3) Map Rendering (Mapbox)

### 3.1 Install dependencies

```bash
npx expo install @rnmapbox/maps
```

### 3.2 Configure Mapbox token

Add to `.env`:
```
EXPO_PUBLIC_MAPBOX_TOKEN=YOUR_TOKEN_HERE
```

### 3.3 Map screen

```tsx
// app/screens/MapScreen.tsx
import React, { useEffect } from 'react';
import { StyleSheet, View } from 'react-native';
import Mapbox from '@rnmapbox/maps';

Mapbox.setAccessToken(process.env.EXPO_PUBLIC_MAPBOX_TOKEN ?? '');

export function MapScreen() {
  useEffect(() => {
    Mapbox.setTelemetryEnabled(false);
  }, []);

  return (
    <View style={styles.container}>
      <Mapbox.MapView style={styles.map}>
        <Mapbox.Camera
          zoomLevel={12}
          centerCoordinate={[-122.4194, 37.7749]} // SF default
        />
      </Mapbox.MapView>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1 },
  map: { flex: 1 },
});
```

**Decision notes**:
- We start with a basic map; pins come next.
- Mapbox is performant for large datasets.

---

## 4) Pin Creation (Photos + Metadata)

### 4.1 Storage bucket
Create a Supabase Storage bucket named `pin-photos`.

**Storage policy idea**:
- Allow authenticated users to upload.
- Allow public read for viewing pins.

### 4.2 Pin data shape

```ts
// app/types.ts
export type Pin = {
  id: string;
  user_id: string;
  caption: string;
  category: string;
  photo_url: string;
  created_at: string;
  latitude: number;
  longitude: number;
};
```

### 4.3 Pin form (photo + caption + category)

```tsx
// app/screens/CreatePinScreen.tsx
import React, { useState } from 'react';
import { Alert, Button, StyleSheet, TextInput, View } from 'react-native';
import * as ImagePicker from 'expo-image-picker';
import { supabase } from '../lib/supabase';

export function CreatePinScreen({ latitude, longitude }: { latitude: number; longitude: number }) {
  const [caption, setCaption] = useState('');
  const [category, setCategory] = useState('');
  const [imageUri, setImageUri] = useState<string | null>(null);

  const handlePickImage = async () => {
    const result = await ImagePicker.launchImageLibraryAsync({ quality: 0.8 });
    if (!result.canceled) {
      setImageUri(result.assets[0].uri);
    }
  };

  const handleSavePin = async () => {
    if (!imageUri) {
      Alert.alert('Photo required', 'Please select a photo.');
      return;
    }

    // 1) Upload photo to storage
    const photoPath = `pins/${Date.now()}.jpg`;
    const photoResponse = await fetch(imageUri);
    const photoBlob = await photoResponse.blob();

    const { error: uploadError } = await supabase.storage
      .from('pin-photos')
      .upload(photoPath, photoBlob, { contentType: 'image/jpeg' });

    if (uploadError) {
      Alert.alert('Upload failed', uploadError.message);
      return;
    }

    const { data: publicUrl } = supabase.storage.from('pin-photos').getPublicUrl(photoPath);

    // 2) Insert pin row
    const { error: insertError } = await supabase
      .from('pins')
      .insert({
        caption,
        category,
        photo_url: publicUrl.publicUrl,
        location: `POINT(${longitude} ${latitude})`,
      });

    if (insertError) {
      Alert.alert('Save failed', insertError.message);
      return;
    }

    Alert.alert('Success', 'Pin created!');
  };

  return (
    <View style={styles.container}>
      <TextInput
        style={styles.input}
        placeholder="Caption"
        value={caption}
        onChangeText={setCaption}
      />
      <TextInput
        style={styles.input}
        placeholder="Category (e.g., Food, Park)"
        value={category}
        onChangeText={setCategory}
      />
      <Button title="Pick Photo" onPress={handlePickImage} />
      <View style={styles.spacer} />
      <Button title="Save Pin" onPress={handleSavePin} />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, padding: 24 },
  input: { borderWidth: 1, borderColor: '#ccc', marginBottom: 12, padding: 12 },
  spacer: { height: 12 },
});
```

**Decision notes**:
- We keep pin creation simple to validate the concept.
- Later, you can add camera capture, category pickers, and offline support.

---

## 5) Next Steps (After MVP)

- Add pin list filtering (category, radius).
- Add user profile editing.
- Add clustering for large pin counts.
- Add content moderation workflow (e.g., flag/report).

---

## Where to go from here

If you want, I can help you:
- wire navigation between screens
- add map pin rendering with a GeoJSON source
- add a pin detail modal
- set up CI and type-safe DB access
