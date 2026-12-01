package com.google.gson.internal.bind;

import com.google.gson.Gson;
import com.google.gson.reflect.TypeToken;
import org.openjdk.jmh.annotations.Benchmark;
import org.openjdk.jmh.annotations.Scope;
import org.openjdk.jmh.annotations.State;
import org.openjdk.jmh.runner.Runner;
import org.openjdk.jmh.runner.RunnerException;
import org.openjdk.jmh.runner.options.Options;
import org.openjdk.jmh.runner.options.OptionsBuilder;

@State(Scope.Thread)
public class TypeAdaptersBenchmark_create_Gson_TypeToken {

  private final Gson gson = new Gson();

  private final TypeToken<Class> classTypeToken = TypeToken.get(Class.class);
  private final TypeToken<java.util.BitSet> bitSetTypeToken = TypeToken.get(java.util.BitSet.class);
  private final TypeToken<Boolean> booleanTypeToken = TypeToken.get(Boolean.class);
  private final TypeToken<Byte> byteTypeToken = TypeToken.get(Byte.class);
  private final TypeToken<Short> shortTypeToken = TypeToken.get(Short.class);
  private final TypeToken<Integer> integerTypeToken = TypeToken.get(Integer.class);
  private final TypeToken<java.util.concurrent.atomic.AtomicInteger> atomicIntegerTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicInteger.class);
  private final TypeToken<java.util.concurrent.atomic.AtomicBoolean> atomicBooleanTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicBoolean.class);
  private final TypeToken<java.util.concurrent.atomic.AtomicIntegerArray> atomicIntegerArrayTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicIntegerArray.class);
  private final TypeToken<java.util.concurrent.atomic.AtomicLongArray> atomicLongArrayTypeToken = TypeToken.get(java.util.concurrent.atomic.AtomicLongArray.class);
  private final TypeToken<Long> longTypeToken = TypeToken.get(Long.class);
  private final TypeToken<Float> floatTypeToken = TypeToken.get(Float.class);
  private final TypeToken<Double> doubleTypeToken = TypeToken.get(Double.class);
  private final TypeToken<Character> characterTypeToken = TypeToken.get(Character.class);
  private final TypeToken<String> stringTypeToken = TypeToken.get(String.class);
  private final TypeToken<java.math.BigDecimal> bigDecimalTypeToken = TypeToken.get(java.math.BigDecimal.class);
  private final TypeToken<java.math.BigInteger> bigIntegerTypeToken = TypeToken.get(java.math.BigInteger.class);
  private final TypeToken<com.google.gson.internal.LazilyParsedNumber> lazilyParsedNumberTypeToken = TypeToken.get(com.google.gson.internal.LazilyParsedNumber.class);
  private final TypeToken<java.lang.StringBuilder> stringBuilderTypeToken = TypeToken.get(java.lang.StringBuilder.class);
  private final TypeToken<java.lang.StringBuffer> stringBufferTypeToken = TypeToken.get(java.lang.StringBuffer.class);
  private final TypeToken<java.net.URL> urlTypeToken = TypeToken.get(java.net.URL.class);
  private final TypeToken<java.net.URI> uriTypeToken = TypeToken.get(java.net.URI.class);
  private final TypeToken<java.net.InetAddress> inetAddressTypeToken = TypeToken.get(java.net.InetAddress.class);
  private final TypeToken<java.util.UUID> uuidTypeToken = TypeToken.get(java.util.UUID.class);
  private final TypeToken<java.util.Currency> currencyTypeToken = TypeToken.get(java.util.Currency.class);
  private final TypeToken<java.util.Calendar> calendarTypeToken = TypeToken.get(java.util.Calendar.class);
  private final TypeToken<java.util.Locale> localeTypeToken = TypeToken.get(java.util.Locale.class);
  private final TypeToken<com.google.gson.JsonElement> jsonElementTypeToken = TypeToken.get(com.google.gson.JsonElement.class);

  @Benchmark
  public void benchmarkClassFactory() {
    TypeAdapters.CLASS_FACTORY.create(gson, classTypeToken);
  }

  @Benchmark
  public void benchmarkBitSetFactory() {
    TypeAdapters.BIT_SET_FACTORY.create(gson, bitSetTypeToken);
  }

  @Benchmark
  public void benchmarkBooleanFactory() {
    TypeAdapters.BOOLEAN_FACTORY.create(gson, booleanTypeToken);
  }

  @Benchmark
  public void benchmarkByteFactory() {
    TypeAdapters.BYTE_FACTORY.create(gson, byteTypeToken);
  }

  @Benchmark
  public void benchmarkShortFactory() {
    TypeAdapters.SHORT_FACTORY.create(gson, shortTypeToken);
  }

  @Benchmark
  public void benchmarkIntegerFactory() {
    TypeAdapters.INTEGER_FACTORY.create(gson, integerTypeToken);
  }

  @Benchmark
  public void benchmarkAtomicIntegerFactory() {
    TypeAdapters.ATOMIC_INTEGER_FACTORY.create(gson, atomicIntegerTypeToken);
  }

  @Benchmark
  public void benchmarkAtomicBooleanFactory() {
    TypeAdapters.ATOMIC_BOOLEAN_FACTORY.create(gson, atomicBooleanTypeToken);
  }

  @Benchmark
  public void benchmarkAtomicIntegerArrayFactory() {
    TypeAdapters.ATOMIC_INTEGER_ARRAY_FACTORY.create(gson, atomicIntegerArrayTypeToken);
  }

  @Benchmark
  public void benchmarkAtomicLongArrayFactory() {
    TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG).nullSafe();
    TypeAdapters.atomicLongArrayAdapter(TypeAdapters.LONG).create(gson, atomicLongArrayTypeToken);
  }

  @Benchmark
  public void benchmarkLongFactory() {
    TypeAdapters.newFactory(Long.class, TypeAdapters.LONG).create(gson, longTypeToken);
  }

  @Benchmark
  public void benchmarkFloatAdapter() {
    TypeAdapters.newFactory(Float.class, TypeAdapters.FLOAT).create(gson, floatTypeToken);
  }

  @Benchmark
  public void benchmarkDoubleAdapter() {
    TypeAdapters.newFactory(Double.class, TypeAdapters.DOUBLE).create(gson, doubleTypeToken);
  }

  @Benchmark
  public void benchmarkCharacterFactory() {
    TypeAdapters.CHARACTER_FACTORY.create(gson, characterTypeToken);
  }

  @Benchmark
  public void benchmarkStringFactory() {
    TypeAdapters.STRING_FACTORY.create(gson, stringTypeToken);
  }

  @Benchmark
  public void benchmarkBigDecimalFactory() {
    TypeAdapters.BIG_DECIMAL_FACTORY.create(gson, bigDecimalTypeToken);
  }

  @Benchmark
  public void benchmarkBigIntegerFactory() {
    TypeAdapters.BIG_INTEGER_FACTORY.create(gson, bigIntegerTypeToken);
  }

  @Benchmark
  public void benchmarkLazilyParsedNumberFactory() {
    TypeAdapters.LAZILY_PARSED_NUMBER_FACTORY.create(gson, lazilyParsedNumberTypeToken);
  }

  @Benchmark
  public void benchmarkStringBuilderFactory() {
    TypeAdapters.STRING_BUILDER_FACTORY.create(gson, stringBuilderTypeToken);
  }

  @Benchmark
  public void benchmarkStringBufferFactory() {
    TypeAdapters.STRING_BUFFER_FACTORY.create(gson, stringBufferTypeToken);
  }

  @Benchmark
  public void benchmarkUrlFactory() {
    TypeAdapters.URL_FACTORY.create(gson, urlTypeToken);
  }

  @Benchmark
  public void benchmarkUriFactory() {
    TypeAdapters.URI_FACTORY.create(gson, uriTypeToken);
  }

  @Benchmark
  public void benchmarkInetAddressFactory() {
    TypeAdapters.INET_ADDRESS_FACTORY.create(gson, inetAddressTypeToken);
  }

  @Benchmark
  public void benchmarkUuidFactory() {
    TypeAdapters.UUID_FACTORY.create(gson, uuidTypeToken);
  }

  @Benchmark
  public void benchmarkCurrencyFactory() {
    TypeAdapters.CURRENCY_FACTORY.create(gson, currencyTypeToken);
  }

  @Benchmark
  public void benchmarkCalendarFactory() {
    TypeAdapters.CALENDAR_FACTORY.create(gson, calendarTypeToken);
  }

  @Benchmark
  public void benchmarkLocaleFactory() {
    TypeAdapters.LOCALE_FACTORY.create(gson, localeTypeToken);
  }

  @Benchmark
  public void benchmarkJsonElementFactory() {
    TypeAdapters.JSON_ELEMENT_FACTORY.create(gson, jsonElementTypeToken);
  }
}
