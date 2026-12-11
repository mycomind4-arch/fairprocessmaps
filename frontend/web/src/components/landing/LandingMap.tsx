"use client";

import { useEffect, useRef, useState } from "react";
import {
  Map as MaplibreMap,
  NavigationControl,
  type Map as MaplibreMapType,
  type StyleSpecification,
} from "@/lib/maplibre";
import "maplibre-gl/dist/maplibre-gl.css";
import { ArrowRight, LocateFixed, MapPin, Search } from "lucide-react";
import propertyThumb from "@/assets/property-thumb.jpg";
import RasterMap from "@/components/RasterMap";
import { supportsWebGL2 } from "@/lib/map-support";

const HUMBOLDT_CENTER: [number, number] = [-124.15, 40.81];
const HUMBOLDT_ZOOM = 11.2;

const SATELLITE_TILES = [
  "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
];
const REFERENCE_TILES = [
  "https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}",
  "https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}",
];
const PARCEL_TILES = [
  "https://tiles.arcgis.com/tiles/KzeiCaQsMoeCfoCq/arcgis/rest/services/Regrid_Nationwide_Parcel_Boundaries_v1/MapServer/tile/{z}/{y}/{x}",
];
const HUMBOLDT_PARCEL_URL =
  "https://cty-gis-web.co.humboldt.ca.us/server/rest/services/Parcels/Parcels/MapServer/0";

interface ParcelInfo {
  apn: string;
  address: string;
  acres: number;
  zoning: string;
  city: string;
}

const MAP_STYLE: StyleSpecification = {
  version: 8,
  sources: {
    satellite: {
      type: "raster",
      tiles: SATELLITE_TILES,
      tileSize: 256,
      attribution: "© Esri, Maxar, Earthstar Geographics",
    },
    reference: {
      type: "raster",
      tiles: REFERENCE_TILES,
      tileSize: 256,
      attribution: "© Esri",
    },
    parcels: {
      type: "raster",
      tiles: PARCEL_TILES,
      tileSize: 256,
      minzoom: 14,
      maxzoom: 18,
      attribution: "© Regrid",
    },
  },
  layers: [
    { id: "background", type: "background", paint: { "background-color": "#25382e" } },
    { id: "satellite", type: "raster", source: "satellite" },
    { id: "reference", type: "raster", source: "reference", paint: { "raster-opacity": 0.92 } },
    { id: "parcels", type: "raster", source: "parcels", paint: { "raster-opacity": 0.82 } },
  ],
};

async function fetchParcelAt(lng: number, lat: number): Promise<ParcelInfo | null> {
  try {
    const url = `${HUMBOLDT_PARCEL_URL}/query?where=&geometry=${lng}%2C${lat}&geometryType=esriGeometryPoint&inSR=4326&spatialRel=esriSpatialRelIntersects&outFields=APN_12,FULLADDR,SITCITY,ACRES,ZONING&returnGeometry=false&f=json`;
    const response = await fetch(url);
    if (!response.ok) return null;
    const data = (await response.json()) as {
      features?: Array<{ attributes: Record<string, string | number | null> }>;
    };
    const attrs = data.features?.[0]?.attributes;
    if (!attrs) return null;
    return {
      apn: String(attrs.APN_12 ?? ""),
      address: String(attrs.FULLADDR ?? ""),
      city: String(attrs.SITCITY ?? ""),
      acres: Number.parseFloat(String(attrs.ACRES ?? "0")) || 0,
      zoning: String(attrs.ZONING ?? ""),
    };
  } catch {
    return null;
  }
}

export function LandingMap() {
  const container = useRef<HTMLDivElement>(null);
  const mapRef = useRef<MaplibreMapType | null>(null);
  const lookupSequence = useRef(0);
  const [raster, setRaster] = useState(false);
  const [loading, setLoading] = useState(true);
  const [parcelLoading, setParcelLoading] = useState(false);
  const [parcel, setParcel] = useState<ParcelInfo | null>(null);
  const [mapCenter, setMapCenter] = useState<[number, number]>(HUMBOLDT_CENTER);
  const [locating, setLocating] = useState(false);
  const [locationError, setLocationError] = useState<string | null>(null);

  async function identifyParcel(lng: number, lat: number) {
    const sequence = ++lookupSequence.current;
    setParcelLoading(true);
    const info = await fetchParcelAt(lng, lat);
    if (sequence !== lookupSequence.current) return;
    setParcel(info);
    setParcelLoading(false);
  }

  function locateUser() {
    if (!navigator.geolocation) {
      setLocationError("Location is not supported by this browser.");
      return;
    }
    setLocating(true);
    setLocationError(null);
    navigator.geolocation.getCurrentPosition(
      (position) => {
        const point: [number, number] = [position.coords.longitude, position.coords.latitude];
        setMapCenter(point);
        mapRef.current?.flyTo({ center: point, zoom: 16, duration: 1200, essential: true });
        void identifyParcel(point[0], point[1]);
        setLocating(false);
      },
      (error) => {
        setLocating(false);
        setLocationError(
          error.code === error.PERMISSION_DENIED
            ? "Location permission was denied. Enable it for this site and try again."
            : "We couldn't determine your current location.",
        );
      },
      { enableHighAccuracy: true, timeout: 10000, maximumAge: 60000 },
    );
  }

  useEffect(() => {
    if (!container.current || mapRef.current) return;
    if (!supportsWebGL2()) {
      setRaster(true);
      setLoading(false);
      return;
    }

    const map = new MaplibreMap({
      container: container.current,
      style: MAP_STYLE,
      center: HUMBOLDT_CENTER,
      zoom: HUMBOLDT_ZOOM,
      attributionControl: { compact: true },
    });
    map.addControl(new NavigationControl({ showCompass: false }), "top-right");
    map.getCanvas().style.cursor = "crosshair";
    map.on("load", () => setLoading(false));
    map.on("click", (event) => void identifyParcel(event.lngLat.lng, event.lngLat.lat));

    mapRef.current = map;
    const fallback = window.setTimeout(() => setLoading(false), 3000);
    return () => {
      window.clearTimeout(fallback);
      map.remove();
      mapRef.current = null;
    };
  }, []);

  const rows: [string, string][] = parcel
    ? [
        ["APN", parcel.apn || "Not listed"],
        ["Zoning", parcel.zoning || "Not listed"],
        ["Acreage", parcel.acres ? `${parcel.acres.toFixed(2)} acres` : "Not listed"],
        ["Source", "Humboldt County GIS"],
      ]
    : [
        ["Map", "Live satellite"],
        ["Parcel lookup", "County GIS"],
        ["Parcel lines", "Zoom 14+"],
        ["Action", "Click any parcel"],
      ];

  const isDefaultCenter =
    mapCenter[0] === HUMBOLDT_CENTER[0] && mapCenter[1] === HUMBOLDT_CENTER[1];
  const ownerSourcesHref = parcel
    ? `/property-sources?apn=${encodeURIComponent(parcel.apn)}&address=${encodeURIComponent(parcel.address)}`
    : null;

  return (
    <div className="relative h-[360px] w-full overflow-hidden md:h-[440px]">
      {raster ? (
        <RasterMap center={mapCenter} zoom={isDefaultCenter ? HUMBOLDT_ZOOM : 16} tiles={SATELLITE_TILES[0]} parcels onClick={(point) => void identifyParcel(point[0], point[1])} />
      ) : (
        <div ref={container} className="h-full w-full" />
      )}

      {loading && (
        <div className="absolute inset-0 z-20 flex items-center justify-center bg-forest/75 backdrop-blur-sm">
          <div className="flex items-center gap-3 rounded-md bg-card/95 px-4 py-3 text-[13px] text-foreground shadow-lg">
            <span className="h-4 w-4 animate-spin rounded-full border-2 border-forest/25 border-t-forest" /> Loading live map…
          </div>
        </div>
      )}

      <a href="/map" className="absolute left-4 right-16 top-4 z-10 flex items-center gap-2.5 rounded-md bg-card/95 px-4 py-3 shadow-md backdrop-blur-sm md:right-[36%]">
        <Search className="h-4 w-4 text-muted-foreground" />
        <span className="min-w-0 flex-1 truncate text-[13px] text-muted-foreground">Search by address, APN, or case number...</span>
        <ArrowRight className="h-3.5 w-3.5 text-forest" />
      </a>

      <button
        type="button"
        onClick={locateUser}
        disabled={locating}
        className="absolute right-3 top-[112px] z-10 flex h-9 w-9 items-center justify-center rounded-md bg-card/95 text-forest shadow-md backdrop-blur-sm transition hover:bg-card disabled:opacity-60"
        title="Use my current location"
        aria-label="Use my current location"
      >
        <LocateFixed className={`h-4 w-4 ${locating ? "animate-pulse" : ""}`} />
      </button>

      {locationError && (
        <div className="absolute left-4 right-4 top-[68px] z-20 rounded-md border border-amber-200 bg-amber-50/95 px-3 py-2 text-xs text-amber-900 shadow-md md:left-auto md:right-16 md:max-w-sm">
          {locationError}
        </div>
      )}

      <div className="absolute bottom-4 right-4 z-10 hidden w-[250px] rounded-md bg-card/95 p-3 shadow-xl backdrop-blur-sm md:block">
        <img src={propertyThumb.src} alt="Humboldt County forest and river landscape" width={800} height={560} loading="lazy" className="h-[60px] w-full rounded-sm object-cover" />
        <div className="mt-2 flex items-start gap-2">
          <MapPin className="mt-0.5 h-4 w-4 shrink-0 text-forest" />
          <div className="min-w-0">
            <h3 className="truncate text-[14px] font-semibold text-foreground">{parcelLoading ? "Looking up parcel…" : parcel?.address || (parcel ? `Parcel ${parcel.apn}` : "Explore a parcel")}</h3>
            <p className="truncate text-[12px] text-muted-foreground">{parcel ? `${parcel.city || "Humboldt County"}, CA` : "Click anywhere on the live map"}</p>
          </div>
        </div>
        <dl className="mt-2 space-y-1 border-t border-border pt-2">
          {rows.map(([label, value]) => (
            <div key={label} className="flex items-baseline justify-between gap-3"><dt className="text-[10px] text-muted-foreground">{label}</dt><dd className="max-w-[140px] truncate text-right text-[10px] font-medium text-foreground">{value}</dd></div>
          ))}
        </dl>
        <a href="/map" className="mt-2 flex items-center justify-center gap-2 rounded-md bg-forest px-4 py-2 text-[11.5px] font-medium text-forest-foreground transition-opacity hover:opacity-90">Open Full Interactive Map <ArrowRight className="h-3.5 w-3.5" /></a>
        {ownerSourcesHref && (
          <a href={ownerSourcesHref} className="mt-2 flex items-center justify-center gap-1 text-[11px] font-semibold text-forest underline-offset-2 hover:underline">
            Check free owner & property sources <ArrowRight className="h-3 w-3" />
          </a>
        )}
      </div>

      <div className="pointer-events-none absolute bottom-4 left-4 z-10 rounded-md bg-forest/85 px-3 py-2 text-[11px] font-medium text-forest-foreground shadow-md backdrop-blur-sm">
        Click a parcel or use <span className="font-semibold">◎</span> to locate yourself
      </div>
    </div>
  );
}
